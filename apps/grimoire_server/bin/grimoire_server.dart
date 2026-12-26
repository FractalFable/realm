import 'dart:async';
import 'dart:io';

import 'package:grimoire_server/grimoire_server.dart';
import 'package:postgres/postgres.dart' show PgException;
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_core/realm_core.dart' show normalizeEmail;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;

const _usage = '''
Usage:
  grimoire_server                          Starts the server.
  grimoire_server invite <email>           Creates an account for someone, and
                                           prints the link for it.
  grimoire_server reset-password <email>   Signs someone out everywhere, and
                                           prints a link for a new password.
                                           Not for the first account.
  grimoire_server reset-admin              Does the same for the first account.
  grimoire_server delete-vault <email>     Deletes all notes of someone who lost
                                           both the passphrase and the recovery
                                           key, so that they can start again.''';

Future<void> main(List<String> args) async {
  try {
    final config = GrimoireServerConfig.fromEnvironment(Platform.environment);
    await switch (args) {
      [] => _serve(config),
      ['invite', final email] => _withDatabase(config, (database) async {
        _printInvite(await database.accounts.createFromHost(email), config);
      }),
      ['reset-password', final email] => _withDatabase(config, (
        database,
      ) async {
        final result = await database.accounts.inviteAgainFromHost(email);
        if (result.errorOrNull?.code == .notFound) {
          throw StateError(
            'There is no such account, or it is the first one: use reset-admin '
            'for that.',
          );
        }
        _printInvite(result, config);
      }),
      ['reset-admin'] => _withDatabase(config, (database) async {
        final token = await database.auth.resetAdmins();
        stdout.writeln(
          'The password of the first account no longer works. Its notes stay, but '
          'only for the same email address, so enter that one again.\n'
          '${_setupHint(token, config)}',
        );
      }),
      ['delete-vault', final email] => _withDatabase(config, (database) async {
        final notes = await database.vaults.deleteVault(
          normalizeEmail(email) ?? email,
        );
        if (notes == null) {
          throw StateError('There is no vault of $email.');
        }
        stdout.writeln('Deleted the vault of $email with $notes notes.');
      }),
      _ => throw const FormatException(_usage),
    };
  } on FormatException catch (e) {
    _fail(e.message);
    // Wrong settings and refusals arrive as StateError.
    // ignore: avoid_catching_errors
  } on StateError catch (e) {
    _fail(e.message);
  } on PgException catch (e) {
    _fail('Database error: ${e.message}');
  } on TimeoutException {
    _fail('The database did not answer in time.');
  } on IOException catch (e) {
    _fail('$e'.replaceAll(RegExp(r'\s+'), ' '));
  }
}

void _fail(String message) {
  stderr.writeln(message);
  exitCode = 1;
}

Future<GrimoireDatabase?> _open(GrimoireServerConfig config) async {
  final url = config.databaseUrl;
  if (url == null) {
    return null;
  }
  Directory folder(String name, String fallback) =>
      switch (Platform.environment[name]?.trim()) {
        null || '' => Directory.fromUri(Platform.script.resolve(fallback)),
        final path => Directory(path),
      };
  return await GrimoireDatabase.open(
    url,
    migrations: folder('MIGRATIONS_DIR', '../migrations/'),
    authMigrationsFolder: folder(
      'AUTH_MIGRATIONS_DIR',
      '../../../packages/realm_auth/migrations/',
    ),
  );
}

Future<void> _withDatabase(
  GrimoireServerConfig config,
  Future<void> Function(GrimoireDatabase database) run,
) async {
  final database = await _open(config);
  if (database == null) {
    throw StateError('Set DATABASE_URL or DATABASE_URL_FILE for this command.');
  }
  try {
    await run(database);
  } finally {
    await database.close();
  }
}

String _link(String path, GrimoireServerConfig config) =>
    config.publicUrl?.resolve(path).toString() ??
    '$path (put the address of this server in front)';

String _setupHint(String token, GrimoireServerConfig config) =>
    'To create the first account, open this link within an hour: '
    '${_link('/#/setup/$token', config)}';

void _printInvite(ApiResult<NewInvite> result, GrimoireServerConfig config) {
  switch (result) {
    case Err(:final error):
      throw StateError(error.message);
    case Ok(value: final invite):
      stdout.writeln(
        'This link lets them choose a password, once, within '
        '${AccountService.inviteLife.inHours} hours:\n'
        '${_link('/#/invite/${invite.token}', config)}',
      );
  }
}

Future<void> _serve(GrimoireServerConfig config) async {
  final database = await _open(config);
  if (database == null) {
    stdout.writeln('No DATABASE_URL set: this server keeps no notes.');
  }
  try {
    final app = createGrimoireServerApp(config, database: database);
    final setupToken = await database?.auth.newSetupToken();
    final address =
        (await InternetAddress.lookup(config.host)).firstOrNull ??
        InternetAddress.loopbackIPv4;
    final server = await app.serve(address: address, port: config.port);
    stdout.writeln(
      'grimoire_server listening on ${address.address}:${server.port}',
    );
    if (setupToken != null) {
      stdout.writeln(_setupHint(setupToken, config));
    }
    await _untilStopped();
    await app.close();
  } finally {
    await database?.close();
  }
}

Future<void> _untilStopped() async {
  final stopped = Completer<void>();
  final signals = [
    for (final signal in [
      ProcessSignal.sigint,
      if (!Platform.isWindows) ProcessSignal.sigterm,
    ])
      signal.watch().listen((_) {
        if (!stopped.isCompleted) {
          stopped.complete();
        }
      }),
  ];
  await stopped.future;
  for (final signal in signals) {
    await signal.cancel();
  }
}

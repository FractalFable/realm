import 'dart:async';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:postgres/postgres.dart' show PgException;
import 'package:relic/relic.dart';

const _usage = '''
Usage:
  corsair_server                Starts the Corsair backend server.
  corsair_server reset-admin    Signs every admin out and prints a new setup
                                link.
  corsair_server invite [<n>]   Prints a link that lets one new player register,
                                or n links.''';

Future<void> main(List<String> args) async {
  try {
    await switch (args) {
      [] => _serve(),
      ['reset-admin'] => _resetAdmin(),
      ['invite'] => _invite('1'),
      ['invite', final count] => _invite(count),
      _ => throw const FormatException(_usage),
    };
  } on FormatException catch (e) {
    _fail(e.message);
    // Startup configuration validation reports invalid settings as StateError.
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

Future<CorsairDatabase?> _openDatabase(
  CorsairServerConfig config, {
  CardCatalog? catalog,
  String packVersion = starterPackVersion,
}) => CorsairDatabase.open(
  Platform.environment,
  config: config,
  catalog: catalog,
  packVersion: packVersion,
  defaultMigrations: Directory.fromUri(
    Platform.script.resolve('../migrations/'),
  ),
  defaultAuthMigrations: Directory.fromUri(
    Platform.script.resolve('../../../packages/realm_auth/migrations/'),
  ),
);

String _setupHint(String token, Uri? publicUrl) {
  final path = '/#/setup/$token';
  return publicUrl == null
      ? 'To create the admin account, open this path at the address of this '
            'server within an hour: $path'
      : 'To create the admin account, open this link within an hour: '
            '${publicUrl.resolve(path)}';
}

Future<void> _resetAdmin() async {
  final config = CorsairServerConfig.fromEnvironment(Platform.environment);
  final database = await _openDatabase(config);
  if (database == null) {
    throw StateError('Set DATABASE_URL or DATABASE_URL_FILE for this command.');
  }
  try {
    final token = await database.auth.resetAdmins();
    stdout.writeln(
      'Every admin is signed out, and their passwords no longer work.\n'
      '${_setupHint(token, config.publicUrl)}',
    );
  } finally {
    await database.close();
  }
}

Future<void> _invite(String countText) async {
  const most = PlayerInviteRepository.maxAtOnce;
  final count = int.tryParse(countText);
  if (count == null || count < 1 || count > most) {
    throw const FormatException(
      'The number of invites has to be from 1 to $most.',
    );
  }
  final config = CorsairServerConfig.fromEnvironment(Platform.environment);
  final database = await _openDatabase(config);
  if (database == null) {
    throw StateError('Set DATABASE_URL or DATABASE_URL_FILE for this command.');
  }
  try {
    final invites = await database.invites.create(count: count);
    stdout.writeln(
      'Each link lets one new player create an account, within '
      '${PlayerInviteRepository.inviteLife.inDays} days:',
    );
    for (final invite in invites) {
      final path = '/#/invite/${invite.code}';
      stdout.writeln(config.publicUrl?.resolve(path) ?? path);
    }
    if (config.publicUrl == null) {
      stdout.writeln('Put the address of this server in front of each.');
    }
    if (config.registrationMode == .open) {
      stdout.writeln(
        'Registration is open, so players can also join without a link.',
      );
    }
  } finally {
    await database.close();
  }
}

Future<void> _serve() async {
  final config = CorsairServerConfig.fromEnvironment(Platform.environment);
  final address =
      (await InternetAddress.lookup(config.host)).firstOrNull ??
      InternetAddress.loopbackIPv4;

  final brandingFolder = Platform.environment['BRANDING_DIR']?.trim() ?? '';
  final cardPack = await loadCardPack(
    config,
    brandingFolder: brandingFolder.isEmpty ? null : Directory(brandingFolder),
  );
  final catalog = buildDefaultCorsairCatalog(customPack: cardPack);
  final packVersion = cardPack == null
      ? starterPackVersion
      : catalog.manifest.version;
  if (cardPack != null) {
    stdout.writeln(
      'Added ${cardPack.cards.length} cards from "${cardPack.name}".',
    );
  }

  final database = await _openDatabase(
    config,
    catalog: catalog,
    packVersion: packVersion,
  );
  if (database == null) {
    stdout.writeln('No DATABASE_URL set: running without a database.');
  }

  try {
    final closed = await database?.adaptToCards() ?? 0;
    if (closed > 0) {
      stdout.writeln(
        'Ended $closed matches without a winner, because the cards have '
        'changed since they started.',
      );
    }
    final app = createCorsairServerApp(
      config: config,
      packVersion: packVersion,
      cardPack: cardPack,
      auth: database?.auth,
      registration: database?.registration,
      profiles: database?.profiles,
      decks: database?.decks,
      cardLists: database?.cardLists,
      rooms: database?.rooms,
      matchmaking: database?.matchmaking,
      matches: database?.matches,
      live: database?.live,
      matchSockets: database?.matchSockets,
    );
    final setupToken = await database?.auth.newSetupToken();
    await _serveUntilStopped(
      app,
      address,
      config.port,
      hints: [if (setupToken != null) _setupHint(setupToken, config.publicUrl)],
    );
  } finally {
    await database?.close();
  }
}

Future<void> _serveUntilStopped(
  RelicApp app,
  InternetAddress address,
  int port, {
  required List<String> hints,
}) async {
  final server = await app.serve(address: address, port: port);
  stdout.writeln(
    'corsair_server listening on ${address.address}:${server.port}',
  );
  hints.forEach(stdout.writeln);

  final shutdown = Completer<void>();
  final subs = <StreamSubscription<ProcessSignal>>[
    ProcessSignal.sigint.watch().listen((_) {
      if (!shutdown.isCompleted) {
        shutdown.complete();
      }
    }),
    if (!Platform.isWindows)
      ProcessSignal.sigterm.watch().listen((_) {
        if (!shutdown.isCompleted) {
          shutdown.complete();
        }
      }),
  ];

  await shutdown.future;
  for (final sub in subs) {
    await sub.cancel();
  }
  await app.close();
}

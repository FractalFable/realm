import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:postgres/postgres.dart' show PgException;
import 'package:realm_auth/realm_auth.dart' show AccountService;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;

const _usage = '''
Usage:
  corsair_server                Starts the Corsair backend server.
  corsair_server reset-admin    Signs every admin out and prints a new setup
                                link.
  corsair_server reset-password <email or player name>
                                Signs a player out everywhere, and prints a
                                link that lets them choose a new password.
  corsair_server invite [<n>]   Prints a link that lets one new player register,
                                or n links.
  corsair_server invite list    Lists the links that can still be used.
  corsair_server invite cancel <id or link>... | all
                                Stops these links, or all of them, from
                                working.
  corsair_server players list   Lists who has an account.
  corsair_server players remove <email or player name>
                                Signs a player out everywhere, and refuses them
                                from now on.
  corsair_server players restore <email or player name>
                                Lets a removed player in again.
  corsair_server matches export <match id>... | all
                                Prints the private logs of online matches, with
                                the hidden cards of both players.
  corsair_server matches read [--moves] [--transcript] [--pack <card pack>]
                              <log file>...
                                Reads such logs, and those that players saved:
                                what went wrong, and who wins with what. Also
                                where the bot would have played otherwise
                                (--moves), and everything that happened
                                (--transcript).''';

Future<void> main(List<String> args) async {
  try {
    await switch (args) {
      [] => _serve(),
      ['reset-admin'] => _resetAdmin(),
      ['reset-password', final first, ...final others] => _resetPassword(
        // A player name can have spaces.
        [first, ...others].join(' '),
      ),
      ['invite'] => _invite('1'),
      ['invite', 'list'] => _listInvites(),
      ['invite', 'cancel', 'all'] => _cancelAllInvites(),
      ['invite', 'cancel', final first, ...final others] => _cancelInvites([
        first,
        ...others,
      ]),
      ['invite', 'cancel'] => throw const FormatException(_usage),
      ['invite', final count] => _invite(count),
      ['players', 'list'] => _listPlayers(),
      ['players', 'remove', final first, ...final others] => _removePlayer(
        [first, ...others].join(' '),
      ),
      ['players', 'restore', final first, ...final others] => _restorePlayer(
        [first, ...others].join(' '),
      ),
      ['matches', 'export', final first, ...final others] => _exportMatches([
        first,
        ...others,
      ]),
      ['matches', 'read', final first, ...final others] => _readMatches([
        first,
        ...others,
      ]),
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

/// Runs [command] with the database, which it needs, and closes it afterwards.
Future<void> _withDatabase(
  Future<void> Function(CorsairServerConfig config, CorsairDatabase database)
  command,
) async {
  final config = CorsairServerConfig.fromEnvironment(Platform.environment);
  final database = await _openDatabase(config);
  if (database == null) {
    throw StateError('Set DATABASE_URL or DATABASE_URL_FILE for this command.');
  }
  try {
    await command(config, database);
  } finally {
    await database.close();
  }
}

Future<void> _resetAdmin() => _withDatabase((config, database) async {
  final token = await database.auth.resetAdmins();
  stdout.writeln(
    'Every admin is signed out, and their passwords no longer work.\n'
    '${_setupHint(token, config.publicUrl)}',
  );
});

Future<void> _resetPassword(String emailOrHandle) => _withDatabase((
  config,
  database,
) async {
  switch (await database.passwordResets.create(emailOrHandle)) {
    case Err(:final error):
      _fail(error.message);
    case Ok(value: final reset):
      final path = '/#/reset/${reset.token}';
      stdout.writeln(
        '${reset.handle ?? 'The player'} (${reset.email}) is signed out, '
        'and the old password no longer works.\n'
        'This link lets them choose a new one, once, within '
        '${AccountService.inviteLife.inHours} hours. Send it only to them:'
        '\n${config.publicUrl?.resolve(path) ?? path}',
      );
      if (config.publicUrl == null) {
        stdout.writeln('Put the address of this server in front of the link.');
      }
  }
});

Future<void> _invite(String countText) async {
  const most = PlayerInviteRepository.maxAtOnce;
  final count = int.tryParse(countText);
  if (count == null || count < 1 || count > most) {
    throw const FormatException(
      'The number of invites has to be from 1 to $most.',
    );
  }
  await _withDatabase((config, database) async {
    final invites = await database.invites.create(count: count);
    stdout.writeln(
      'Each link lets one new player create an account, within '
      '${PlayerInviteRepository.inviteLife.inDays} days. The ID in front of it '
      'is for "invite cancel":',
    );
    for (final invite in invites) {
      final path = '/#/invite/${invite.code}';
      stdout.writeln(
        '${invite.id}  ${config.publicUrl?.resolve(path) ?? path}',
      );
    }
    if (config.publicUrl == null) {
      stdout.writeln('Put the address of this server in front of each link.');
    }
    _noteOpenRegistration(config);
  });
}

Future<void> _listInvites() => _withDatabase((config, database) async {
  final invites = await database.invites.list();
  if (invites.isEmpty) {
    stdout.writeln('No invite link can be used now.');
  } else {
    stdout.writeln('ID        Made                  Works until');
    for (final invite in invites) {
      stdout.writeln(
        '${invite.id}  ${_minute(invite.createdAt)}  '
        '${_minute(invite.expiresAt)}',
      );
    }
  }
  _noteOpenRegistration(config);
});

Future<void> _cancelInvites(List<String> idsOrLinks) =>
    _withDatabase((config, database) async {
      for (final idOrLink in idsOrLinks) {
        if (await database.invites.cancel(idOrLink)) {
          stdout.writeln('Cancelled $idOrLink');
        } else {
          _fail(
            'Nothing to cancel for $idOrLink: no such invite, or it was used, '
            'cancelled, or has expired. If it was used, that player has an '
            'account.',
          );
        }
      }
      _noteOpenRegistration(config);
    });

Future<void> _cancelAllInvites() => _withDatabase((config, database) async {
  final count = await database.invites.cancelAll();
  stdout.writeln('Invite links cancelled: $count');
  _noteOpenRegistration(config);
});

Future<void> _listPlayers() => _withDatabase((config, database) async {
  final players = await database.access.list();
  if (players.isEmpty) {
    stdout.writeln('Nobody has an account yet.');
  }
  for (final player in players) {
    stdout.writeln(
      '${player.handle ?? 'No name yet'} (${player.email}), since '
      '${_minute(player.joinedAt)}'
      '${switch (player.removedAt) {
        final time? => ', REMOVED ${_minute(time)}',
        null => '',
      }}',
    );
  }
  await _noteWhoElseCanJoin(config, database);
});

Future<void> _removePlayer(String emailOrHandle) =>
    _withDatabase((config, database) async {
      switch (await database.access.remove(emailOrHandle)) {
        case Err(:final error):
          _fail(error.message);
        case Ok(value: final player):
          stdout.writeln(
            '${player.handle ?? 'The player'} (${player.email}) is signed out '
            'everywhere and cannot come back. A match that is open ends within '
            'a few minutes. "players restore" lets them in again.',
          );
          await _noteWhoElseCanJoin(config, database);
      }
    });

Future<void> _restorePlayer(String emailOrHandle) => _withDatabase((
  config,
  database,
) async {
  switch (await database.access.restore(emailOrHandle)) {
    case Err(:final error):
      _fail(error.message);
    case Ok(value: final player):
      stdout.writeln(
        '${player.handle ?? 'The player'} (${player.email}) can sign in '
        'again${player.hasPassword ? ', with the same password.' : ', after '
                  '"reset-password", because there is no password.'}',
      );
  }
});

/// Somebody who was removed could make a new account in these ways.
Future<void> _noteWhoElseCanJoin(
  CorsairServerConfig config,
  CorsairDatabase database,
) async {
  if (config.registrationMode == .open) {
    stdout.writeln(
      'Registration is open, so anyone can create an account. Set '
      'CORSAIR_REGISTRATION_MODE=inviteOnly to choose who can.',
    );
  } else if (await database.invites.list() case final invites
      when invites.isNotEmpty) {
    stdout.writeln(
      'Whoever has an unused invite link can still create an account. There '
      'are ${invites.length}: see "invite list".',
    );
  }
}

Future<void> _exportMatches(List<String> ids) =>
    _withDatabase((config, database) async {
      final (catalog, packVersion, _) = await _loadCards(config);
      final matches = database.matchRepository;
      final logs = <MatchRecord>[];
      for (final id in ids.join() == 'all' ? await matches.listIds() : ids) {
        if (await matches.loadLog(id, catalog, packVersion: packVersion)
            case final log?) {
          logs.add(log);
        } else {
          _fail('There is no match $id.');
        }
      }
      stdout.writeln(jsonEncode(matchLogsToJson(logs)));
    });

Future<void> _readMatches(List<String> args) async {
  var (showsMoves, showsTranscript) = (false, false);
  CardPackManifest? pack;
  final logs = <MatchRecord>[];
  List<MatchRecord> load(String path) {
    try {
      return switch (jsonDecode(File(path).readAsStringSync())) {
        final Map<String, Object?> json => matchLogsFromJson(json),
        _ => throw const FormatException('This is not a match log.'),
      };
    } on FormatException catch (e) {
      throw FormatException('$path: ${e.message}');
    }
  }

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--moves':
        showsMoves = true;
      case '--transcript':
        showsTranscript = true;
      case '--pack' when i + 1 < args.length:
        pack = CardPackManifest.parse(File(args[++i]).readAsStringSync());
      case final option when option.startsWith('-'):
        throw const FormatException(_usage);
      case final path:
        logs.addAll(load(path));
    }
  }
  final review = MatchLogReview(buildDefaultCorsairCatalog(customPack: pack));
  void section(String title, List<String> lines) => stdout.writeAll([
    '== $title ==',
    if (lines.isEmpty) 'None.' else ...lines,
    '',
    '',
  ], '\n');

  if (showsTranscript) {
    for (final log in logs) {
      section('Match', MatchLogReview.transcript(log));
    }
  }
  if (showsMoves) {
    section('Where the bot would have played otherwise', [
      for (final log in logs)
        for (final move in review.otherMoves(log)) ...[
          '${log.id} #${move.step}, turn ${move.turn}, ${move.seat.name}',
          '  Played: ${move.played}',
          '  Bot:    ${move.bot}',
        ],
    ]);
  }
  section('Problems', review.problems(logs));
  section('Statistics', review.statistics(logs));
}

/// The cards that the server plays with, their version, and the owner's own.
Future<(CardCatalog, String, CardPackManifest?)> _loadCards(
  CorsairServerConfig config,
) async {
  final pack = await loadCardPack(config, brandingFolder: _brandingFolder());
  final catalog = buildDefaultCorsairCatalog(customPack: pack);
  return (
    catalog,
    pack == null ? starterPackVersion : catalog.manifest.version,
    pack,
  );
}

Directory? _brandingFolder() {
  final path = Platform.environment['BRANDING_DIR']?.trim() ?? '';
  return path.isEmpty ? null : Directory(path);
}

void _noteOpenRegistration(CorsairServerConfig config) {
  if (config.registrationMode == .open) {
    stdout.writeln(
      'Registration is open, so players can also join without a link.',
    );
  }
}

/// [time] to the minute, such as `2026-01-31 18:05 UTC`.
String _minute(DateTime time) =>
    '${time.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} '
    'UTC';

Future<void> _serve() async {
  final config = CorsairServerConfig.fromEnvironment(Platform.environment);
  final address =
      (await InternetAddress.lookup(config.host)).firstOrNull ??
      InternetAddress.loopbackIPv4;

  final (catalog, packVersion, cardPack) = await _loadCards(config);
  if (cardPack != null) {
    stdout.writeln(
      cardPack.replacesBuiltIn
          ? 'Plays "${catalog.rules.name}" with only the '
                '${cardPack.cards.length} cards from "${cardPack.name}".'
          : 'Added ${cardPack.cards.length} cards from "${cardPack.name}".',
    );
  }

  final database = await _openDatabase(
    config,
    catalog: catalog,
    packVersion: packVersion,
  );
  if (database == null) {
    stdout.writeln('No DATABASE_URL set: running without a database.');
    if (cardPack != null) {
      stdout.writeln(
        'So there are no accounts, and everyone who can reach this server can '
        'get your cards.',
      );
    }
  } else if (cardPack != null && config.registrationMode == .open) {
    stdout.writeln(
      'Only players can get your cards, but anyone can create an account. Set '
      'CORSAIR_REGISTRATION_MODE=inviteOnly to choose who can.',
    );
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

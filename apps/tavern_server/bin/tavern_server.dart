import 'dart:async';
import 'dart:io';

import 'package:postgres/postgres.dart' show PgException;
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart';
import 'package:tavern_server/tavern_server.dart';

const _usage = '''
Usage:
  tavern_server                      Starts the server.
  tavern_server import-menu <file>   Replaces the whole menu with a JSON file.
  tavern_server import-venue <file>  Replaces the venue's name, branding and
                                     opening hours with a JSON file.''';

Future<void> main(List<String> args) async {
  try {
    await switch (args) {
      [] => _serve(),
      ['import-menu', final file] => _importMenu(File(file)),
      ['import-venue', final file] => _importVenue(File(file)),
      _ => throw const FormatException(_usage),
    };
  } on FormatException catch (e) {
    _fail(e.message);
    // Realm's startup checks report a bad setup this way.
    // ignore: avoid_catching_errors
  } on StateError catch (e) {
    _fail(e.message);
  } on PgException catch (e) {
    _fail('Database error: ${e.message}');
  } on TimeoutException {
    _fail('The database did not answer in time.');
  } on IOException catch (e) {
    // Names the address or port, never the database URL. TLS errors have line
    // breaks in them.
    _fail('$e'.replaceAll(RegExp(r'\s+'), ' '));
  }
}

/// The variable [name], or `null` if it is unset or blank, as Docker Compose
/// passes on a variable that nobody filled in.
String? _setting(String name) {
  final value = Platform.environment[name]?.trim() ?? '';
  return value.isEmpty ? null : value;
}

int _readPort() {
  final text = _setting('PORT') ?? '8080';
  final port = int.tryParse(text);
  if (port == null || port < 0 || port > 65535) {
    throw StateError('PORT must be a number from 0 to 65535, not "$text".');
  }
  return port;
}

void _fail(String message) {
  stderr.writeln(message);
  exitCode = 1;
}

/// Tavern's database, or `null` if none is configured.
Future<TavernDatabase?> _openDatabase() => TavernDatabase.open(
  Platform.environment,
  // The same place next to `bin/` in this repository and in a container.
  defaultMigrations: Directory.fromUri(
    Platform.script.resolve('../migrations/'),
  ),
  // Only right in this repository. A container sets AUTH_MIGRATIONS_DIR.
  defaultAuthMigrations: Directory.fromUri(
    Platform.script.resolve('../../../packages/realm_auth/migrations/'),
  ),
);

/// Runs [import] on the database, which has to be configured.
Future<void> _import(
  Future<void> Function(TavernDatabase database) import,
) async {
  final database = await _openDatabase();
  if (database == null) {
    throw StateError('Set DATABASE_URL or DATABASE_URL_FILE to import a file.');
  }
  try {
    await import(database);
  } finally {
    await database.close();
  }
}

Future<void> _importMenu(File file) async {
  final menu = readMenuFile(file);
  await _import((database) => database.menu.replace(menu));
  final items = menu.categories.expand((category) => category.items);
  stdout.writeln(
    'Imported ${menu.categories.length} categories, ${items.length} items.',
  );
}

Future<void> _importVenue(File file) async {
  final venue = readVenueFile(file);
  await _import((database) => database.venue.replace(venue));
  stdout.writeln('Imported the details of ${venue.branding.name}.');
}

Future<void> _serve() async {
  // Check every setting before the database is migrated. Only listening on the
  // address can still fail after that. This is accepted: migrations only add
  // things, so an older server keeps working and the next start carries on.
  final menuFile = _setting('TAVERN_MENU_FILE');
  final venueFile = _setting('TAVERN_VENUE_FILE');
  if (readSecret(Platform.environment, 'DATABASE_URL') != null) {
    for (final (name, file, command) in [
      ('TAVERN_MENU_FILE', menuFile, 'import-menu'),
      ('TAVERN_VENUE_FILE', venueFile, 'import-venue'),
    ]) {
      if (file != null) {
        throw StateError(
          'Set either a database or $name, not both. To load the file into the '
          'database, run `tavern_server $command <file>`.',
        );
      }
    }
  }
  final port = _readPort();
  final host = _setting('HOST') ?? '127.0.0.1';
  final address =
      (await InternetAddress.lookup(host)).firstOrNull ??
      InternetAddress.loopbackIPv4;
  final venue = venueFile == null ? null : readVenueFile(File(venueFile));

  final database = await _openDatabase();
  if (database == null) {
    stdout.writeln('No DATABASE_URL set: running without a database.');
  }
  try {
    final needsVenue =
        await database?.venue.load() == InMemoryVenueRepository.placeholder;
    final app = createTavernServerApp(
      venue: database?.venue ?? InMemoryVenueRepository(venue),
      menu:
          database?.menu ??
          (menuFile == null
              ? null
              : InMemoryMenuRepository(readMenuFile(File(menuFile)))),
      trustProxy: _setting('TRUST_PROXY') == 'true',
    );
    await _serveUntilStopped(
      app,
      address,
      port,
      hint: needsVenue
          ? 'No venue details yet, so guests see a placeholder. Add them with '
                '`tavern_server import-venue <file>`.'
          : null,
    );
  } finally {
    // Open connections would keep the program running after a failed start.
    await database?.close();
  }
}

Future<void> _serveUntilStopped(
  RelicApp app,
  InternetAddress address,
  int port, {
  String? hint,
}) async {
  final server = await app.serve(address: address, port: port);
  stdout.writeln(
    'tavern_server listening on ${address.address}:${server.port}',
  );
  if (hint != null) {
    stdout.writeln(hint);
  }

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

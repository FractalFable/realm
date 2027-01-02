import 'dart:io';

import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';

import '../db/database.dart';

/// A throwaway Postgres server for tests, on a free local port.
///
/// Needs the Postgres server programs (`apt install postgresql` or
/// `brew install postgresql@16`), but no running service and no setup.
/// Postgres 16 is used when it is installed, as in production.
///
/// ```dart
/// late TestPostgres postgres;
/// setUpAll(() async => postgres = await TestPostgres.start());
/// tearDownAll(() => postgres.stop());
/// ```
class TestPostgres._(
  final String _bin,
  final Directory _directory,
  final int _port,
) {
  /// Creates and starts an empty server.
  ///
  /// [nextPort] is for the test of this class.
  static Future<TestPostgres> start({
    @visibleForTesting Future<int> Function() nextPort = _freePort,
  }) async {
    final bin = _findPrograms();
    final directory = Directory.systemTemp.createTempSync('realm_pg_');
    try {
      if (_isRoot) {
        await _run('chown', ['postgres', directory.path]);
      }
      final data = '${directory.path}/data';
      await _run('$bin/initdb', [
        ...['--pgdata', data, '--username', 'postgres', '--auth', 'trust'],
        ...['--encoding', 'UTF8', '--locale', 'C', '--no-sync'],
      ], asServer: true);
      return TestPostgres._(
        bin,
        directory,
        await _startServer(bin, directory, nextPort),
      );
    } on Object {
      directory.deleteSync(recursive: true);
      rethrow;
    }
  }

  /// Starts the server in [directory] and returns its port.
  ///
  /// Another test that runs at the same time can take a free port before this
  /// server does, so this tries a few.
  static Future<int> _startServer(
    String bin,
    Directory directory,
    Future<int> Function() nextPort,
  ) async {
    for (var triesLeft = 4; ; triesLeft--) {
      final port = await nextPort();
      final log = '${directory.path}/log_$port';
      // Without fsync it is much faster, and nobody needs this data later.
      final options =
          '-p $port -c listen_addresses=127.0.0.1 -c fsync=off '
          '-c unix_socket_directories=';
      try {
        await _run('$bin/pg_ctl', [
          ...['start', '--wait', '--pgdata', '${directory.path}/data'],
          ...['--log', log, '--options', options],
        ], asServer: true);
        return port;
      } on _ProgramException catch (error) {
        final file = File(log);
        final said = file.existsSync() ? file.readAsStringSync() : '';
        if (triesLeft == 0 || !said.contains('Address already in use')) {
          throw _ProgramException('${error.message}\n$said');
        }
      }
    }
  }

  int _databases = 0;

  /// The address of the database [name] on this server.
  String url(String name) =>
      'postgres://postgres@127.0.0.1:$_port/$name?sslmode=disable';

  /// Creates a database and returns its name for [url] and [dumpSchema].
  ///
  /// It is empty, or a copy of the database [copyOf], to which nobody may be
  /// connected.
  Future<String> createDatabase({String? copyOf}) async {
    final name = 'test_${++_databases}';
    final admin = await Connection.openFromUrl(url('postgres'));
    await admin.execute(
      'CREATE DATABASE $name${copyOf == null ? '' : ' TEMPLATE $copyOf'}',
    );
    await admin.close();
    return name;
  }

  /// Creates an empty database and opens it. Close the pool after the test.
  Future<Pool<void>> openEmptyDatabase() async =>
      openDatabase(url(await createDatabase()));

  /// The SQL that `pg_dump` prints for the tables in [database], without
  /// the migrator's own table.
  ///
  /// The format depends on the Postgres version, so compare it only with
  /// another dump from this server.
  Future<String> dumpSchema(String database) async {
    final dump = await _run('$_bin/pg_dump', [
      ...['--schema-only', '--no-owner', '--no-privileges'],
      ...['--exclude-table', 'schema_migrations', '--dbname', url(database)],
    ]);
    return dump
        .split('\n')
        .where((line) => !_dumpNoise.hasMatch(line))
        .join('\n');
  }

  /// These lines hold a random token.
  static final _dumpNoise = RegExp(r'^\\(un)?restrict ');

  /// Stops the server and deletes its data.
  Future<void> stop() async {
    await _run('$_bin/pg_ctl', [
      ...['stop', '--mode', 'immediate', '--pgdata', '${_directory.path}/data'],
    ], asServer: true);
    _directory.deleteSync(recursive: true);
  }
}

/// A program of Postgres ended with an error.
class const _ProgramException(final String message) implements Exception {
  @override
  String toString() => message;
}

String _findPrograms() {
  final linux = Directory('/usr/lib/postgresql');
  final versions = [
    if (linux.existsSync())
      for (final entry in linux.listSync()) entry.path.split('/').last,
  ]..sort((a, b) => (int.tryParse(b) ?? 0).compareTo(int.tryParse(a) ?? 0));
  final folders = [
    '/usr/lib/postgresql/16/bin',
    '/opt/homebrew/opt/postgresql@16/bin',
    '/usr/local/opt/postgresql@16/bin',
    for (final version in versions) '/usr/lib/postgresql/$version/bin',
    ...?Platform.environment['PATH']?.split(':'),
  ];
  for (final folder in folders) {
    if (File('$folder/initdb').existsSync()) {
      return folder;
    }
  }
  throw StateError(
    'These tests need the Postgres server programs. Install them with '
    '`apt install postgresql` or `brew install postgresql@16`.',
  );
}

/// Postgres refuses to run as root, which is what cloud agent sessions use.
final _isRoot = '${Process.runSync('id', ['-u']).stdout}'.trim() == '0';

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<String> _run(
  String program,
  List<String> arguments, {
  bool asServer = false,
}) async {
  final wrap = asServer && _isRoot;
  final result = await Process.run(
    wrap ? 'runuser' : program,
    wrap ? ['-u', 'postgres', '--', program, ...arguments] : arguments,
    // The server user may not be allowed into the current folder.
    workingDirectory: Directory.systemTemp.path,
  );
  if (result.exitCode != 0) {
    throw _ProgramException(
      '$program failed:\n${result.stdout}${result.stderr}',
    );
  }
  return '${result.stdout}';
}

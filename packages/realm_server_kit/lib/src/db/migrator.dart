import 'dart:async';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';

import 'database.dart';

/// One numbered SQL file.
@immutable
class const Migration._({
  required final int version,
  required final String fileName,
  required final String sql,
}) {
  static const _noTransaction = '-- realm:no-transaction';

  /// Whether the file asks to run outside a transaction, which
  /// `CREATE INDEX CONCURRENTLY` needs.
  bool get isTransactional => sql.split('\n').first.trim() != _noTransaction;
}

/// The migrations that one app or shared package owns.
@immutable
class const MigrationSource._({
  required final String name,
  required final List<Migration> migrations,
}) {
  /// Reads every `NNNN_<slug>.sql` in [directory], owned by [name].
  ///
  /// Throws a [StateError] if the folder is missing or empty, a file name does
  /// not fit, a file commits or rolls back, or the numbers are not 1, 2, 3 and
  /// so on. Two branches that both
  /// add the next number therefore fail in tests, not in production.
  factory MigrationSource.fromDirectory(String name, Directory directory) {
    if (!directory.existsSync()) {
      throw StateError('$name: no migrations folder at ${directory.path}.');
    }
    final migrations = <Migration>[];
    for (final file in directory.listSync().whereType<File>()) {
      final fileName = file.uri.pathSegments.last;
      if (!fileName.endsWith('.sql')) {
        continue;
      }
      final match = _fileName.firstMatch(fileName);
      if (match == null) {
        throw StateError('$name: $fileName is not named NNNN_<slug>.sql.');
      }
      // So that a Windows checkout has the same checksum.
      final sql = file.readAsStringSync().replaceAll('\r\n', '\n');
      if (_endsTransaction.hasMatch(sql)) {
        throw StateError(
          '$name: $fileName must not end the transaction it runs in.',
        );
      }
      migrations.add(
        Migration._(
          version: int.parse(match[1]!),
          fileName: fileName,
          sql: sql,
        ),
      );
    }
    if (migrations.isEmpty) {
      throw StateError('$name: no migrations in ${directory.path}.');
    }
    migrations.sort((a, b) => a.fileName.compareTo(b.fileName));
    for (final (i, migration) in migrations.indexed) {
      if (migration.version != i + 1) {
        throw StateError(
          '$name: expected migration ${i + 1}, found ${migration.fileName}.',
        );
      }
    }
    return MigrationSource._(
      name: name,
      migrations: List.unmodifiable(migrations),
    );
  }

  /// Catches the usual spellings before anything runs. A plain `END;` also
  /// closes a function body, so that one is left to the check when it runs.
  static final _endsTransaction = RegExp(
    r'(^|;)\s*((COMMIT|ROLLBACK|ABORT)(\s+(WORK|TRANSACTION))?'
    r'|END\s+(WORK|TRANSACTION))(\s+AND\s+(NO\s+)?CHAIN)?'
    r'\s*(;|--|/\*|(?![\s\S]))',
    caseSensitive: false,
    multiLine: true,
  );

  static final _fileName = RegExp(r'^(\d{4})_[a-z0-9_]+\.sql$');
}

/// Applies the pending migrations of [sources], in order, and returns the names
/// of the files it ran.
///
/// Each file runs in its own transaction, so a failing one leaves no trace and
/// the ones before it stay applied. The exception is a file that starts with
/// `-- realm:no-transaction`: if it fails, whatever it left behind (such as an
/// invalid index) has to be dropped by hand before the next start.
///
/// A Postgres advisory lock makes a second server that starts at the same time
/// wait, then find nothing to do.
///
/// Throws a [StateError] that names the file if one fails, or if an applied one
/// was edited. Versions in the database that [sources] does not know are fine:
/// that is an older server after a rollback.
Future<List<String>> migrate(
  Pool<void> database,
  List<MigrationSource> sources,
) => database.withConnection((connection) async {
  await _lock(connection);
  try {
    return await _applyPending(connection, sources);
  } finally {
    // A closed connection has already released the lock.
    if (connection.isOpen) {
      await connection.execute('SELECT pg_advisory_unlock($_lockKey)');
    }
  }
});

/// Any fixed number works, as long as nothing else locks the same one.
const _lockKey = 7236418052;

/// Building an index on a big table can take far longer than a normal query.
const _timeout = Duration(hours: 1);

/// Asks again and again instead of waiting inside `pg_advisory_lock`, because
/// `CREATE INDEX CONCURRENTLY` waits for every running statement. A server
/// waiting there and one building an index would block each other.
Future<void> _lock(Connection connection) async {
  final waited = Stopwatch()..start();
  while (waited.elapsed < _timeout) {
    final result = await connection.execute(
      'SELECT pg_try_advisory_lock($_lockKey)',
    );
    if (result.single.single == true) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw StateError('Another server is still applying migrations.');
}

Future<List<String>> _applyPending(
  Connection connection,
  List<MigrationSource> sources,
) async {
  await connection.execute('''
CREATE TABLE IF NOT EXISTS schema_migrations (
  source text NOT NULL,
  version integer NOT NULL,
  file_name text NOT NULL,
  checksum text NOT NULL,
  applied_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (source, version)
)''');
  final ran = <String>[];
  for (final source in sources) {
    for (final migration in source.migrations) {
      final label = '${source.name}/${migration.fileName}';
      final found = await connection.execute(
        Sql.named('''
SELECT checksum = $_checksum FROM schema_migrations
WHERE source = @source AND version = @version'''),
        parameters: {
          'source': source.name,
          'version': migration.version,
          'sql': migration.sql,
        },
      );
      if (found.isNotEmpty) {
        if (found.single.single != true) {
          throw StateError(
            '$label was edited after it was applied. Restore it and put the '
            'change in a new migration.',
          );
        }
        continue;
      }
      try {
        if (migration.isTransactional) {
          await connection.runTx((tx) async {
            final before = await _transactionId(tx);
            await _run(tx, migration);
            if (await _transactionId(tx) != before) {
              throw StateError(
                '$label ended its own transaction, so it may be partly '
                'applied. Remove the COMMIT, ROLLBACK or END from it and undo '
                'what it did.',
              );
            }
            await _record(tx, source, migration);
          });
        } else {
          await _run(connection, migration);
          await _record(connection, source, migration);
        }
      } on PgException catch (e) {
        throw StateError(_explain(label, migration, e.message));
      } on TimeoutException {
        throw StateError(_explain(label, migration, 'timed out'));
      }
      ran.add(label);
    }
  }
  return ran;
}

const _checksum = "encode(sha256(convert_to(@sql:text, 'UTF8')), 'hex')";

String _explain(String label, Migration migration, String cause) {
  final next = migration.isTransactional
      ? 'It runs in one transaction, so nothing is half done, unless the file '
            'itself ended that transaction.'
      : 'It ran outside a transaction, so drop what it left behind before the '
            'next start (for an index: DROP INDEX CONCURRENTLY IF EXISTS).';
  return '$label failed: $cause. $next';
}

/// Changes if a migration ends the transaction that it runs in.
Future<Object?> _transactionId(Session session) async =>
    (await session.execute('SELECT pg_current_xact_id()::text')).single.single;

Future<void> _run(Session session, Migration migration) =>
    session.executeAll(migration.sql, ignoreRows: true, timeout: _timeout);

Future<void> _record(
  Session session,
  MigrationSource source,
  Migration migration,
) => session.execute(
  Sql.named('''
INSERT INTO schema_migrations (source, version, file_name, checksum)
VALUES (@source, @version, @fileName, $_checksum)'''),
  parameters: {
    'source': source.name,
    'version': migration.version,
    'fileName': migration.fileName,
    'sql': migration.sql,
  },
);

/// Opens the database at [url] as [openDatabase] does, and applies what is
/// missing of [sources] as [migrate] does. If that fails, it closes the
/// connections again, or they would keep the program running.
Future<Pool<void>> openMigratedDatabase(
  String url,
  List<MigrationSource> sources,
) async {
  final pool = openDatabase(url);
  try {
    await migrate(pool, sources);
  } on Object {
    await pool.close();
    rethrow;
  }
  return pool;
}

import 'package:postgres/postgres.dart';

/// Looks at the database itself.
class ServerHealthRepository(final Pool<void> _database) {
  /// How long the database takes for the simplest question, with the wait for a
  /// free connection.
  Future<Duration> delay() async {
    final watch = Stopwatch()..start();
    await _database.execute('SELECT 1');
    return watch.elapsed;
  }

  /// How much room the database takes up, in bytes.
  Future<int> size() async {
    final rows = await _database.execute(
      'SELECT pg_database_size(current_database())',
    );
    return rows.single.single! as int;
  }

  /// When the newest backup was made, or `null` if the backup service has not
  /// told of any.
  Future<DateTime?> lastBackupAt() async {
    final rows = await _database.execute('SELECT made_at FROM last_backup');
    return rows.isEmpty ? null : rows.single.single! as DateTime;
  }
}

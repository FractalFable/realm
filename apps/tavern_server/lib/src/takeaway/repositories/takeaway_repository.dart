import 'package:postgres/postgres.dart';

/// Stores in Postgres whether staff have paused takeaway.
class TakeawayRepository(final Pool<void> _database) {
  /// Whether takeaway is paused.
  Future<bool> isPaused() async {
    final rows = await _database.execute(
      'SELECT EXISTS (SELECT FROM takeaway_pause)',
    );
    return rows.single.single! as bool;
  }

  /// Pauses takeaway, or ends the pause. Changes nothing if it is so already.
  Future<void> setPaused({required bool isPaused}) => _database.execute(
    isPaused
        ? 'INSERT INTO takeaway_pause DEFAULT VALUES ON CONFLICT DO NOTHING'
        : 'DELETE FROM takeaway_pause',
  );
}

import 'package:postgres/postgres.dart';

/// Stores in Postgres whether staff have paused takeaway, and knows what time
/// it is at the venue.
class TakeawayRepository(
  final Pool<void> _database, {

  /// Where the venue is, such as `Europe/London`.
  required final String _timeZone,
}) {
  /// Whether the time zone is one of a place, or `UTC`. Postgres also takes
  /// others, but `XYZ-3` is nowhere, and it has no summer time for `CET`.
  Future<bool> knowsTimeZone() async {
    final rows = await _database.execute(
      Sql.named('''
SELECT FROM pg_timezone_names
WHERE name = @zone:text AND (name LIKE '%/%' OR name = 'UTC')'''),
      parameters: {'zone': _timeZone},
    );
    return rows.isNotEmpty;
  }

  /// Whether takeaway is paused, and what the venue's own clock shows at [now].
  Future<({bool isPaused, DateTime localTime})> load(DateTime now) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT EXISTS (SELECT FROM takeaway_pause),
  @now:timestamptz AT TIME ZONE @zone:text'''),
      parameters: {'now': now, 'zone': _timeZone},
    );
    final row = rows.single;
    return (isPaused: row[0]! as bool, localTime: row[1]! as DateTime);
  }

  /// Pauses takeaway, or ends the pause. Changes nothing if it is so already.
  Future<void> setPaused({required bool isPaused}) => _database.execute(
    isPaused
        ? 'INSERT INTO takeaway_pause DEFAULT VALUES ON CONFLICT DO NOTHING'
        : 'DELETE FROM takeaway_pause',
  );
}

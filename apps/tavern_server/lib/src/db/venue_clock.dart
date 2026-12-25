import 'package:postgres/postgres.dart';

/// Tells the time at the venue. Postgres knows the time zones.
class VenueClock(
  final Pool<void> _database, {

  /// Says where the venue is now, such as `Europe/London`. It has to be one that
  /// [isTimeZone] knows.
  required final String Function() _timeZone,
  final DateTime Function() _clock = DateTime.now,
}) {
  /// The clock of a venue in [timeZone], such as `Europe/London`. Throws a
  /// [StateError] if there is no such time zone. Tests can set the [clock].
  static Future<VenueClock> open(
    Pool<void> database, {
    required String timeZone,
    DateTime Function() clock = DateTime.now,
  }) async {
    if (!await isTimeZone(database, timeZone)) {
      throw StateError(
        'TIME_ZONE must be a name such as Europe/London, not "$timeZone".',
      );
    }
    return VenueClock(database, timeZone: () => timeZone, clock: clock);
  }

  /// Whether [name] is the time zone of a place, or `UTC`. Postgres also takes
  /// others, but `XYZ-3` is nowhere, and it has no summer time for `CET`.
  static Future<bool> isTimeZone(Pool<void> database, String name) async {
    final rows = await database.execute(
      Sql.named('''
SELECT FROM pg_timezone_names
WHERE name = @zone:text AND (name LIKE '%/%' OR name = 'UTC')'''),
      parameters: {'zone': name},
    );
    return rows.isNotEmpty;
  }

  /// This moment, and what the venue's own clock shows, as if that were UTC.
  Future<VenueTime> now() async {
    final moment = _clock();
    final rows = await _database.execute(
      Sql.named('SELECT @now:timestamptz AT TIME ZONE @zone:text'),
      parameters: {'now': moment, 'zone': _timeZone()},
    );
    return (moment: moment, local: rows.single.single! as DateTime);
  }
}

/// A moment, and what the venue's own clock shows then, as if that were UTC.
typedef VenueTime = ({DateTime moment, DateTime local});

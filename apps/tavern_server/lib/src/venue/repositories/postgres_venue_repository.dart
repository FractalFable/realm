import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'venue_repository.dart';

/// Keeps the venue's details in Postgres.
final class PostgresVenueRepository(final Pool<void> _database)
    implements VenueRepository {
  @override
  Future<Venue> load() async {
    // One statement, so details that are being replaced are never half read.
    final rows = await _database.execute('''
SELECT name, primary_color_argb, tagline, logo_url,
  (SELECT jsonb_agg(p) FROM opening_periods p) AS weekly,
  (SELECT jsonb_agg(jsonb_build_object(
      'day', d.day, 'note', d.note,
      'periods', (SELECT jsonb_agg(p) FROM special_periods p WHERE p.day = d.day)
    )) FROM special_days d) AS special_days
FROM venue''');
    if (rows.isEmpty) {
      return InMemoryVenueRepository.placeholder;
    }
    final columns = rows.single.toColumnMap();
    final weekly = <Weekday, List<OpeningPeriod>>{};
    for (final row in _rows(columns['weekly'])) {
      final day = Weekday.values[(row['weekday']! as int) - 1];
      (weekly[day] ??= []).add(_period(row));
    }
    return Venue(
      branding: VenueBranding(
        name: columns['name']! as String,
        primaryColorArgb: columns['primary_color_argb']! as int,
        tagline: columns['tagline'] as String?,
        logoUrl: switch (columns['logo_url']) {
          null => null,
          final url => Uri.parse(url as String),
        },
      ),
      openingHours: OpeningHoursDto(
        weekly: weekly,
        specialDays: [
          for (final row in _rows(columns['special_days']))
            SpecialDayDto(
              date: DateTime.parse('${row['day']}T00:00:00Z'),
              periods: _rows(row['periods']).map(_period).toList(),
              note: switch (row['note']) {
                null => null,
                final note => LocalizedText.fromJson(
                  note as Map<String, Object?>,
                ),
              },
            ),
        ],
      ),
    );
  }

  /// Replaces all details with [venue], or changes nothing if that fails.
  Future<void> replace(Venue venue) => _database.runTx((tx) async {
    // Guests can still read the old details while a second import waits here.
    await tx.execute('LOCK TABLE venue IN SHARE ROW EXCLUSIVE MODE');
    await tx.execute('DELETE FROM special_days');
    await tx.execute('DELETE FROM opening_periods');
    await tx.execute('DELETE FROM venue');
    final Venue(:branding, :openingHours) = venue;
    await tx.execute(
      Sql.named('''
INSERT INTO venue (name, primary_color_argb, tagline, logo_url)
VALUES (@name, @color:int8, @tagline, @logoUrl)'''),
      parameters: {
        'name': branding.name,
        'color': branding.primaryColorArgb,
        'tagline': branding.tagline,
        'logoUrl': branding.logoUrl?.toString(),
      },
    );
    for (final MapEntry(key: day, value: periods)
        in openingHours.weekly.entries) {
      for (final period in periods) {
        await tx.execute(
          Sql.named('''
INSERT INTO opening_periods (weekday, opens_at, closes_at)
VALUES (@weekday:int4, @opensAt:int4, @closesAt:int4)'''),
          parameters: {'weekday': day.index + 1, ..._times(period)},
        );
      }
    }
    for (final day in openingHours.specialDays) {
      await tx.execute(
        Sql.named(
          'INSERT INTO special_days (day, note) VALUES (@day:date, @note:jsonb)',
        ),
        parameters: {'day': day.date, 'note': day.note?.toJson()},
      );
      for (final period in day.periods) {
        await tx.execute(
          Sql.named('''
INSERT INTO special_periods (day, opens_at, closes_at)
VALUES (@day:date, @opensAt:int4, @closesAt:int4)'''),
          parameters: {'day': day.date, ..._times(period)},
        );
      }
    }
  });
}

/// Rows that Postgres sent as JSON. `null` if there are none.
List<Map<String, Object?>> _rows(Object? json) =>
    ((json ?? const <Object?>[]) as List<Object?>).cast();

OpeningPeriod _period(Map<String, Object?> row) => OpeningPeriod(
  opensAt: row['opens_at']! as int,
  closesAt: row['closes_at']! as int,
);

Map<String, Object?> _times(OpeningPeriod period) => {
  'opensAt': period.opensAt,
  'closesAt': period.closesAt,
};

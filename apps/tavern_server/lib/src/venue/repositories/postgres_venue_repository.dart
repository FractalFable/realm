import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../activity/staff_changes.dart';
import '../../db/uuid.dart';
import 'venue_repository.dart';

/// Keeps the venue's details in Postgres. The activity log says which account
/// changed them, if there is one: it is called `by` here.
final class PostgresVenueRepository(final Pool<void> _database)
    implements VenueRepository {
  @override
  Future<Venue> load() async {
    // One statement, so details that are being replaced are never half read.
    final rows = await _database.execute(
      '''
SELECT name, primary_color_argb, tagline, logo_url, venue_logo.id AS logo_id,
  (SELECT jsonb_agg(p) FROM opening_periods p) AS weekly,
  (SELECT jsonb_agg(jsonb_build_object(
      'day', d.day, 'note', d.note,
      'periods', (SELECT jsonb_agg(p) FROM special_periods p WHERE p.day = d.day)
    )) FROM special_days d) AS special_days
FROM (VALUES (1)) AS one LEFT JOIN venue ON true LEFT JOIN venue_logo ON true''',
    );
    final columns = rows.single.toColumnMap();
    final logoId = columns['logo_id'] as String?;
    final weekly = <Weekday, List<OpeningPeriod>>{};
    for (final row in _rows(columns['weekly'])) {
      final day = Weekday.values[(row['weekday']! as int) - 1];
      (weekly[day] ??= []).add(_period(row));
    }
    return Venue(
      logoId: logoId,
      // Admins can enter the hours before the name.
      branding: columns['name'] == null
          ? InMemoryVenueRepository.placeholder.branding
          : VenueBranding(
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

  /// Changes the name, the color and the tagline, and nothing else.
  Future<void> saveBranding({
    required String name,
    required int primaryColorArgb,
    required String? tagline,
    required String by,
  }) => _database.runTx((tx) async {
    await _lock(tx);
    final rows = await tx.execute(
      'SELECT name::text, primary_color_argb, tagline::text FROM venue',
    );
    final [oldName, oldColor, oldTagline] =
        rows.firstOrNull ?? const [null, null, null];
    await tx.execute(
      Sql.named('''
INSERT INTO venue (name, primary_color_argb, tagline)
VALUES (@name, @color:int8, @tagline)
ON CONFLICT (only_row) DO UPDATE SET name = excluded.name,
  primary_color_argb = excluded.primary_color_argb,
  tagline = excluded.tagline'''),
      parameters: {'name': name, 'color': primaryColorArgb, 'tagline': tagline},
    );
    final parts = <ChangedPart>{
      if (name != oldName) .name,
      if (primaryColorArgb != oldColor) .color,
      if (tagline != oldTagline) .tagline,
    };
    if (parts.isNotEmpty) {
      await noteChange(
        tx,
        .brandingChanged,
        ActivityChangeDto(
          name: name,
          oldName: name == oldName ? null : oldName as String?,
          parts: parts,
        ),
        by: by,
      );
    }
  });

  /// Gives the venue the logo in [file], instead of any that it had. Does
  /// nothing if it has this one already.
  Future<void> setLogo(Uint8List file, {required String by}) =>
      _database.runTx((tx) async {
        // First, as an import does, so that neither waits for the other.
        await _lock(tx);
        final same = await tx.execute(
          Sql.named('''
SELECT FROM venue_logo WHERE file = @file:bytea
  AND NOT EXISTS (SELECT FROM venue WHERE logo_url IS NOT NULL)'''),
          parameters: {'file': file},
        );
        if (same.isNotEmpty) {
          return;
        }
        await tx.execute('UPDATE venue SET logo_url = NULL');
        await tx.execute(
          Sql.named('''
INSERT INTO venue_logo (id, file) VALUES (gen_random_uuid(), @file:bytea)
ON CONFLICT (only_row) DO UPDATE SET id = excluded.id, file = excluded.file'''),
          parameters: {'file': file},
        );
        await noteChange(tx, .logoChanged, ActivityChangeDto(), by: by);
      });

  /// Leaves the venue without a logo.
  Future<void> deleteLogo({required String by}) => _database.runTx((tx) async {
    await _lock(tx);
    final linked = await tx.execute(
      'UPDATE venue SET logo_url = NULL WHERE logo_url IS NOT NULL',
    );
    final uploaded = await tx.execute('DELETE FROM venue_logo');
    if (linked.affectedRows + uploaded.affectedRows > 0) {
      await noteChange(tx, .logoDeleted, ActivityChangeDto(), by: by);
    }
  });

  /// The logo with this [id], or `null` if the venue does not have it.
  Future<Uint8List?> logoFile(String id) async {
    if (!isUuid(id)) {
      return null;
    }
    final rows = await _database.execute(
      Sql.named('SELECT file FROM venue_logo WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return rows.firstOrNull?.first as Uint8List?;
  }

  /// Changes the hours of a normal week, and leaves the special days.
  Future<void> saveWeekly(
    Map<Weekday, List<OpeningPeriod>> weekly, {
    required String by,
  }) => _database.runTx((tx) async {
    await _lock(tx);
    final before = await _weekly(tx);
    await tx.execute('DELETE FROM opening_periods');
    await _insertWeekly(tx, weekly);
    if (await _weekly(tx) != before) {
      await noteChange(tx, .weeklyHoursChanged, ActivityChangeDto(), by: by);
    }
  });

  /// Takes the special days on the dates in [remove] out, and then puts those
  /// in [add] in. Changes nothing if that is not possible, and says why.
  Future<SpecialDaysProblem?> changeSpecialDays({
    required List<DateTime> remove,
    required List<SpecialDayDto> add,
    required String by,
  }) async {
    try {
      await _database.runTx((tx) async {
        await _lock(tx);
        final before = await _specialDays(tx);
        for (final day in remove) {
          await tx.execute(
            Sql.named('DELETE FROM special_days WHERE day = @day:date'),
            parameters: {'day': day},
          );
        }
        await _insertSpecialDays(tx, add);
        final after = await _specialDays(tx);
        final days = [
          for (final day in {...before.keys, ...after.keys})
            if (before[day] != after[day]) DateTime.parse('${day}T00:00:00Z'),
        ];
        if (days.isNotEmpty) {
          await noteChange(
            tx,
            .specialDaysChanged,
            ActivityChangeDto(days: days),
            by: by,
          );
        }
      });
      return null;
    } on UniqueViolationException {
      return .taken;
    } on ServerException catch (e) {
      if (e.constraintName == 'special_periods_overlap') {
        return .overlap;
      }
      rethrow;
    }
  }

  /// Replaces all details with [venue], or changes nothing if that fails. An
  /// uploaded logo stays, unless [venue] says where another one is.
  Future<void> replace(Venue venue) => _database.runTx((tx) async {
    await _lock(tx);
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
    if (branding.logoUrl != null) {
      await tx.execute('DELETE FROM venue_logo');
    }
    await _insertWeekly(tx, openingHours.weekly);
    await _insertSpecialDays(tx, openingHours.specialDays);
  });

  /// Lets one change of the hours, or one import, follow the other. Guests can
  /// still read the old details meanwhile.
  static Future<void> _lock(TxSession tx) =>
      tx.execute('LOCK TABLE venue IN SHARE ROW EXCLUSIVE MODE');

  /// The hours of a normal week as text, to see whether they are the same.
  static Future<String?> _weekly(TxSession tx) async {
    final rows = await tx.execute('''
SELECT jsonb_agg(p ORDER BY weekday, opens_at)::text FROM opening_periods p''');
    return rows.single.single as String?;
  }

  /// The special days as text, by date.
  static Future<Map<String, String>> _specialDays(TxSession tx) async {
    final rows = await tx.execute('''
SELECT d.day::text, jsonb_build_array(d.note, (
  SELECT jsonb_agg(p ORDER BY opens_at) FROM special_periods p
  WHERE p.day = d.day))::text
FROM special_days d''');
    return {for (final [day, text] in rows) day! as String: text! as String};
  }

  static Future<void> _insertWeekly(
    TxSession tx,
    Map<Weekday, List<OpeningPeriod>> weekly,
  ) async {
    for (final MapEntry(key: day, value: periods) in weekly.entries) {
      for (final period in periods) {
        await tx.execute(
          Sql.named('''
INSERT INTO opening_periods (weekday, opens_at, closes_at)
VALUES (@weekday:int4, @opensAt:int4, @closesAt:int4)'''),
          parameters: {'weekday': day.index + 1, ..._times(period)},
        );
      }
    }
  }

  static Future<void> _insertSpecialDays(
    TxSession tx,
    List<SpecialDayDto> days,
  ) async {
    for (final day in days) {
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
  }
}

/// Why special days could not be changed.
enum SpecialDaysProblem {
  /// There is already a special day on one of the dates.
  taken,

  /// One of them is still open when the next one opens.
  overlap,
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

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Stores the happy hours in Postgres.
class HappyHourRepository(final Pool<void> _database) {
  /// Every happy hour, in the order in which they start.
  Future<List<HappyHourDto>> load() async {
    final rows = await _database.execute('''
SELECT id::text, weekdays, starts_at, ends_at, percent_off, category_ids
FROM happy_hours ORDER BY weekdays[1], starts_at, ends_at, id''');
    return [
      for (final [id, days, starts, ends, percentOff, categoryIds] in rows)
        HappyHourDto(
          id: id! as String,
          days: {
            for (final day in days! as List<Object?>)
              Weekday.values[day! as int],
          },
          hours: OpeningPeriod(opensAt: starts! as int, closesAt: ends! as int),
          percentOff: percentOff! as int,
          categoryIds: (categoryIds as List<Object?>?)?.cast<String>().toSet(),
        ),
    ];
  }

  /// Adds [happyHour], or changes the one with its id.
  Future<ApiResult<void>> save(HappyHourDto happyHour) async {
    final HappyHourDto(:id, :days, :hours, :percentOff, :categoryIds) =
        happyHour;
    if (id != null && !isUuid(id)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      // One at a time, or two at once could both be the last that fits.
      await tx.execute('LOCK TABLE happy_hours IN SHARE ROW EXCLUSIVE MODE');
      if (id == null) {
        final count = await tx.execute(
          'SELECT count(*)::int4 FROM happy_hours',
        );
        if (count.single.single! as int >= maxHappyHours) {
          return Err(_tooMany);
        }
      }
      final result = await tx.execute(
        Sql.named(
          id == null
              ? '''
INSERT INTO happy_hours
  (weekdays, starts_at, ends_at, percent_off, category_ids)
VALUES (@days:_int4, @starts:int4, @ends:int4, @percent:int4, @categories:_text)'''
              : '''
UPDATE happy_hours SET weekdays = @days:_int4, starts_at = @starts:int4,
  ends_at = @ends:int4, percent_off = @percent:int4,
  category_ids = @categories:_text
WHERE id = @id:uuid''',
        ),
        parameters: {
          'days': [for (final day in days) day.index],
          'starts': hours.opensAt,
          'ends': hours.closesAt,
          'percent': percentOff,
          'categories': categoryIds?.toList(),
          'id': ?id,
        },
      );
      return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
    });
  }

  /// Removes a happy hour.
  Future<ApiResult<void>> delete(String id) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.execute(
      Sql.named('DELETE FROM happy_hours WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
  }
}

final _notFound = ApiError(code: .notFound, message: 'No such happy hour.');
final _tooMany = ApiError(
  code: .conflict,
  message: 'A venue can have up to $maxHappyHours happy hours.',
  fieldErrors: const {'happyHours': 'tooMany'},
);

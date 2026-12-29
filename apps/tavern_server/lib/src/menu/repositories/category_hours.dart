import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// When guests can order from each category that has hours of its own, by its
/// id.
Future<Map<String, List<WeeklyHoursDto>>> readCategoryHours(
  Session session,
) async {
  final rows = await session.execute('''
SELECT category_id::text, weekdays, starts_at, ends_at FROM menu_category_hours
ORDER BY category_id, position''');
  final hours = <String, List<WeeklyHoursDto>>{};
  for (final row in rows) {
    final [id, days, starts, ends] = row;
    (hours[id! as String] ??= []).add(
      WeeklyHoursDto(
        days: {
          for (final day in days! as List<Object?>) Weekday.values[day! as int],
        },
        hours: OpeningPeriod(opensAt: starts! as int, closesAt: ends! as int),
      ),
    );
  }
  return hours;
}

/// Replaces when guests can order from a category.
Future<void> saveCategoryHours(
  TxSession tx,
  String categoryId,
  List<WeeklyHoursDto> hours,
) async {
  await tx.execute(
    Sql.named('DELETE FROM menu_category_hours WHERE category_id = @id'),
    parameters: {'id': categoryId},
  );
  for (final (position, WeeklyHoursDto(:days, :hours)) in hours.indexed) {
    await tx.execute(
      Sql.named('''
INSERT INTO menu_category_hours
  (category_id, position, weekdays, starts_at, ends_at)
VALUES (@id, @position, @days:_int4, @starts:int4, @ends:int4)'''),
      parameters: {
        'id': categoryId,
        'position': position,
        'days': [for (final day in days) day.index],
        'starts': hours.opensAt,
        'ends': hours.closesAt,
      },
    );
  }
}

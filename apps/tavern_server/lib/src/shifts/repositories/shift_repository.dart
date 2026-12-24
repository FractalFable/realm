import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Reads and changes the staff's shifts in Postgres.
class ShiftRepository(final Pool<void> _database) {
  /// Who works when during the seven days from [firstDay].
  ///
  /// All from one moment, so that every shift has its person.
  Future<ScheduleDto> load(DateTime firstDay) => _database.runTx(
    settings: TransactionSettings(
      isolationLevel: .repeatableRead,
      accessMode: .readOnly,
    ),
    (tx) async {
      final week = {'first': firstDay};
      const inWeek = 'day >= @first:date AND day < @first:date + 7';
      final people = await tx.execute(
        Sql.named('''
SELECT id::text, display_name::text, disabled_at IS NULL
FROM accounts LEFT JOIN staff_profiles ON account_id = id
WHERE disabled_at IS NULL
  OR id IN (SELECT account_id FROM shifts WHERE $inWeek)
ORDER BY display_name COLLATE "und-x-icu" NULLS LAST, email'''),
        parameters: week,
      );
      final types = await tx.execute('''
SELECT id::text, name::text, starts_at, ends_at FROM shift_types
ORDER BY starts_at, name COLLATE "und-x-icu"''');
      final shifts = await tx.execute(
        Sql.named('''
SELECT s.id::text, s.account_id::text, day, name::text, starts_at, ends_at
FROM shifts s LEFT JOIN staff_profiles p ON p.account_id = s.account_id
WHERE $inWeek
ORDER BY day, starts_at, display_name COLLATE "und-x-icu" NULLS LAST, s.id'''),
        parameters: week,
      );
      return ScheduleDto(
        firstDay: firstDay,
        people: [
          for (final row in people)
            ShiftPersonDto(
              accountId: row[0]! as String,
              displayName: row[1] as String?,
              isActive: row[2]! as bool,
            ),
        ],
        types: [
          for (final row in types)
            ShiftTypeDto(
              id: row[0]! as String,
              name: row[1]! as String,
              hours: _hours(row, 2),
            ),
        ],
        shifts: [
          for (final row in shifts)
            ShiftDto(
              id: row[0]! as String,
              accountId: row[1]! as String,
              day: row[2]! as DateTime,
              name: row[3] as String?,
              hours: _hours(row, 4),
            ),
        ],
      );
    },
  );

  /// Adds or changes a shift of someone whose account is not switched off.
  Future<ApiResult<void>> save(SaveShiftRequest shift) async {
    final id = shift.id;
    if (!isUuid(shift.accountId)) {
      return Err(_noPerson);
    }
    if (id != null && !isUuid(id)) {
      return Err(_notFound);
    }
    try {
      return await _database.runTx((tx) async {
        // One change at a time. Two that overlap would otherwise wait for each
        // other in the constraint, and Postgres would end one with an error.
        await tx.execute('LOCK TABLE shifts IN SHARE ROW EXCLUSIVE MODE');
        // Nobody can switch the account off until this is done.
        final person = await tx.execute(
          Sql.named('''
SELECT FROM accounts WHERE id = @account:uuid AND disabled_at IS NULL
FOR SHARE'''),
          parameters: {'account': shift.accountId},
        );
        if (person.isEmpty) {
          return Err(_noPerson);
        }
        final result = await tx.execute(
          Sql.named(
            id == null
                ? '''
INSERT INTO shifts (account_id, day, name, starts_at, ends_at)
VALUES (@account:uuid, @day:date, @name:text, @starts:int4, @ends:int4)'''
                : '''
UPDATE shifts SET account_id = @account:uuid, day = @day:date,
  name = @name:text, starts_at = @starts:int4, ends_at = @ends:int4
WHERE id = @id:uuid''',
          ),
          parameters: {
            'account': shift.accountId,
            'day': shift.day,
            'name': shift.name,
            ..._minutes(shift.hours),
            'id': ?id,
          },
        );
        return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
      });
    } on ServerException catch (e) {
      if (e.constraintName != 'shifts_overlap') {
        rethrow;
      }
      return Err(_overlap);
    }
  }

  /// Removes a shift.
  Future<ApiResult<void>> delete(String id) =>
      _changeOne(id, 'DELETE FROM shifts');

  /// Adds or changes a kind of shift.
  Future<ApiResult<void>> saveType(SaveShiftTypeRequest type) async {
    final values = {'name': type.name, ..._minutes(type.hours)};
    try {
      if (type.id case final id?) {
        return await _changeOne(
          id,
          'UPDATE shift_types '
          'SET name = @name:text, starts_at = @starts:int4, ends_at = @ends:int4',
          values,
        );
      }
      await _database.execute(
        Sql.named(
          'INSERT INTO shift_types (name, starts_at, ends_at) '
          'VALUES (@name:text, @starts:int4, @ends:int4)',
        ),
        parameters: values,
      );
      return const Ok(null);
    } on UniqueViolationException catch (e) {
      if (e.constraintName != 'shift_types_name_key') {
        rethrow;
      }
      return Err(_taken);
    }
  }

  /// Removes a kind of shift. Shifts stay as they are.
  Future<ApiResult<void>> deleteType(String id) =>
      _changeOne(id, 'DELETE FROM shift_types');

  Future<ApiResult<void>> _changeOne(
    String id,
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.execute(
      Sql.named('$sql WHERE id = @id:uuid'),
      parameters: {...parameters, 'id': id},
    );
    return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
  }

  static OpeningPeriod _hours(ResultRow row, int first) => OpeningPeriod(
    opensAt: row[first]! as int,
    closesAt: row[first + 1]! as int,
  );

  static Map<String, Object?> _minutes(OpeningPeriod hours) => {
    'starts': hours.opensAt,
    'ends': hours.closesAt,
  };
}

final _notFound = ApiError(code: .notFound, message: 'It is no longer there.');
final _noPerson = ApiError(
  code: .notFound,
  message: 'This person cannot get shifts.',
  fieldErrors: const {'accountId': 'notFound'},
);
final _overlap = ApiError(
  code: .conflict,
  message: 'This person already works at that time.',
  fieldErrors: const {'hours': 'overlap'},
);
final _taken = ApiError(
  code: .conflict,
  message: 'There is already a kind of shift with this name.',
  fieldErrors: const {'name': 'taken'},
);

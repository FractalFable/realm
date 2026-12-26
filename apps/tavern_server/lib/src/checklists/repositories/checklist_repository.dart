import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Stores in Postgres what staff have to do, and what is done.
class ChecklistRepository(final Pool<void> _database) {
  static const _columns =
      'id::text, name::text, tasks, days, starts_at, ends_at, every_minutes, '
      'changed_at';

  /// The database's day in UTC, so that its own time zone does not matter.
  static const _today = "(now() AT TIME ZONE 'UTC')::date";

  /// All checklists, and what was done on [day]. Without one, what is done in
  /// every round that can still be open.
  Future<ChecklistsDto> load({DateTime? day}) => _database.runTx(
    settings: TransactionSettings(
      isolationLevel: .repeatableRead,
      accessMode: .readOnly,
    ),
    (tx) async {
      final checklists = await tx.execute('''
SELECT $_columns FROM checklists
ORDER BY starts_at, name COLLATE "und-x-icu", name''');
      final ticks = await tx.execute(
        Sql.named('''
SELECT checklist_id::text, day, start_minute, task, display_name::text, done_at
FROM checklist_ticks LEFT JOIN staff_profiles ON account_id = done_by
WHERE ${day == null ? 'day >= $_today - 5' : 'day = @day:date'}
ORDER BY done_at, checklist_id, day, start_minute, task'''),
        parameters: {'day': ?day},
      );
      return ChecklistsDto(
        checklists: [
          for (final row in checklists)
            ChecklistDto(
              id: row[0]! as String,
              name: row[1]! as String,
              tasks: _tasks(row),
              schedule: _schedule(row),
              changedAt: row[7]! as DateTime,
            ),
        ],
        ticks: [
          for (final row in ticks)
            ChecklistTickDto(
              checklistId: row[0]! as String,
              day: row[1]! as DateTime,
              startMinute: row[2]! as int,
              task: row[3]! as String,
              doneBy: row[4] as String?,
              doneAt: row[5]! as DateTime,
            ),
        ],
      );
    },
  );

  /// Stores that [accountId] has done a task, or that nobody has. Returns
  /// whether that is new.
  ///
  /// [isOpen] says whether staff can still work on a round of a schedule.
  Future<ApiResult<bool>> tick(
    TickTaskRequest request, {
    required String accountId,
    required bool Function(ChecklistSchedule schedule, ChecklistRound round)
    isOpen,
  }) async {
    if (!isUuid(request.checklistId)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      // Admins cannot change it until this is done.
      final rows = await tx.execute(
        Sql.named(
          'SELECT $_columns FROM checklists WHERE id = @id:uuid FOR SHARE',
        ),
        parameters: {'id': request.checklistId},
      );
      if (rows.isEmpty) {
        return Err(_notFound);
      }
      final row = rows.single;
      final schedule = _schedule(row);
      final round = schedule.roundAt(request.day, request.startMinute);
      if (round == null ||
          !isOpen(schedule, round) ||
          !_tasks(row).contains(request.task)) {
        return Err(_notOpen);
      }
      // Nobody can look at these any more.
      await tx.execute(
        Sql.named(
          'DELETE FROM checklist_ticks WHERE day < $_today - @history:int4',
        ),
        parameters: {'history': checklistHistory.inDays},
      );
      final result = await tx.execute(
        Sql.named(
          request.isDone
              ? '''
INSERT INTO checklist_ticks (checklist_id, day, start_minute, task, done_by)
VALUES (@id:uuid, @day:date, @start:int4, @task:text, @account:uuid)
ON CONFLICT DO NOTHING'''
              : '''
DELETE FROM checklist_ticks
WHERE checklist_id = @id:uuid AND day = @day:date
  AND start_minute = @start:int4 AND task = @task:text''',
        ),
        parameters: {
          'id': request.checklistId,
          'day': request.day,
          'start': request.startMinute,
          'task': request.task,
          if (request.isDone) 'account': accountId,
        },
      );
      return Ok(result.affectedRows > 0);
    });
  }

  /// Notes that staff hear now of the [late] rounds of checklists, all or none.
  /// Returns the ids of those with a round that they have not heard of yet.
  Future<Set<String>> noteLate(List<(String, ChecklistRound)> late) async {
    await _database.execute(
      Sql.named(
        'DELETE FROM checklist_notices WHERE day < $_today - @history:int4',
      ),
      parameters: {'history': checklistHistory.inDays},
    );
    final result = await _database.execute(
      Sql.named('''
INSERT INTO checklist_notices (checklist_id, day, start_minute)
SELECT id, day::date, start
FROM unnest(@ids:_text, @days:_text, @starts:_int4) AS late (list, day, start)
JOIN checklists ON id = list::uuid
-- In one order, so that two servers do not wait for each other.
ORDER BY id, day, start
ON CONFLICT DO NOTHING
RETURNING checklist_id::text'''),
      parameters: {
        'ids': [for (final (id, _) in late) id],
        'days': [for (final (_, round) in late) round.day.toIso8601String()],
        'starts': [for (final (_, round) in late) round.startMinute],
      },
    );
    return {for (final row in result) row[0]! as String};
  }

  /// Adds or changes a checklist.
  Future<ApiResult<void>> save(SaveChecklistRequest checklist) async {
    final id = checklist.id;
    if (id != null && !isUuid(id)) {
      return Err(_notFound);
    }
    final ChecklistSchedule(:days, :hours, :everyMinutes) = checklist.schedule;
    const columns = 'tasks, days, starts_at, ends_at, every_minutes';
    const values =
        '@tasks:_text, @days:_int4, @starts:int4, @ends:int4, @every:int4';
    try {
      final result = await _database.execute(
        Sql.named(
          id == null
              ? 'INSERT INTO checklists (name, $columns) '
                    'VALUES (@name:text, $values)'
              : '''
UPDATE checklists SET name = @name:text, ($columns) = ROW ($values),
  changed_at = CASE WHEN ROW ($columns) IS DISTINCT FROM ROW ($values)
    THEN now() ELSE changed_at END
WHERE id = @id:uuid''',
        ),
        parameters: {
          'id': ?id,
          'name': checklist.name,
          'tasks': checklist.tasks,
          'days': [
            for (final day in Weekday.values)
              if (days.contains(day)) day.index + 1,
          ],
          'starts': hours.opensAt,
          'ends': hours.closesAt,
          'every': everyMinutes,
        },
      );
      return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
    } on UniqueViolationException catch (e) {
      if (e.constraintName != 'checklists_name_key') {
        rethrow;
      }
      return Err(_taken);
    }
  }

  /// Removes a checklist, with all that was done.
  Future<ApiResult<void>> delete(String id) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.execute(
      Sql.named('DELETE FROM checklists WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
  }

  static List<String> _tasks(ResultRow row) => (row[2]! as List).cast();

  static ChecklistSchedule _schedule(ResultRow row) => ChecklistSchedule(
    days: {
      for (final day in (row[3]! as List).cast<int>()) Weekday.values[day - 1],
    },
    hours: OpeningPeriod(opensAt: row[4]! as int, closesAt: row[5]! as int),
    everyMinutes: row[6] as int?,
  );
}

final _notFound = ApiError(code: .notFound, message: 'It is no longer there.');
final _notOpen = ApiError(
  code: .conflict,
  message: 'This cannot be ticked off now. The checklist may have changed.',
  fieldErrors: const {'round': 'closed'},
);
final _taken = ApiError(
  code: .conflict,
  message: 'There is already a checklist with this name.',
  fieldErrors: const {'name': 'taken'},
);

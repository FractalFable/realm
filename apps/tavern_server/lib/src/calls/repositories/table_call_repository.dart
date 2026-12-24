import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Stores in Postgres who called the staff to their table.
class TableCallRepository(final Pool<void> _database) {
  /// Adds a call from the table with this [code], unless it has an open one of
  /// this [kind]. Returns the table, and whether it added one.
  Future<ApiResult<({GuestTableDto table, bool isNew})>> add(
    TableCode code,
    TableCallKind kind,
  ) async {
    // The lock keeps the table from being deleted until the call is there.
    final rows = await _database.execute(
      Sql.named('''
WITH found AS (
  SELECT id, name, zone FROM venue_tables WHERE code = @code FOR KEY SHARE
), added AS (
  INSERT INTO table_calls (table_id, kind) SELECT id, @kind:text FROM found
  ON CONFLICT (table_id, kind) WHERE finished_at IS NULL DO NOTHING
  RETURNING id
)
SELECT name::text, zone::text, EXISTS (SELECT 1 FROM added) FROM found'''),
      parameters: {'code': code.value, 'kind': kind.name},
    );
    return switch (rows.firstOrNull) {
      null => Err(_noTable),
      final row => Ok((
        table: GuestTableDto(name: row[0]! as String, zone: row[1] as String?),
        isNew: row[2]! as bool,
      )),
    };
  }

  /// What the table with this [code] has called for, and nobody has finished.
  Future<ApiResult<MyTableCallsDto>> openAt(TableCode code) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT c.kind FROM venue_tables t
LEFT JOIN table_calls c ON c.table_id = t.id AND c.finished_at IS NULL
WHERE t.code = @code'''),
      parameters: {'code': code.value},
    );
    return rows.isEmpty
        ? Err(_noTable)
        : Ok(
            MyTableCallsDto([
              for (final row in rows)
                if (row.first case final String kind) .fromName(kind),
            ]),
          );
  }

  /// Every open call, oldest first.
  Future<TableCallListDto> open() async {
    final rows = await _database.execute('''
SELECT c.id::text, c.kind, c.called_at, t.name::text, t.zone::text
FROM table_calls c JOIN venue_tables t ON t.id = c.table_id
WHERE c.finished_at IS NULL
ORDER BY c.called_at, c.id''');
    return TableCallListDto([
      for (final row in rows)
        TableCallDto(
          id: row[0]! as String,
          kind: .fromName(row[1]! as String),
          calledAt: row[2]! as DateTime,
          table: GuestTableDto(
            name: row[3]! as String,
            zone: row[4] as String?,
          ),
        ),
    ]);
  }

  /// Finishes a call, and remembers that [accountId] did it. Returns whether it
  /// was still open.
  Future<ApiResult<bool>> finish(String id, {required String accountId}) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    // The clock may have been set back since the call.
    final finished = await _database.execute(
      Sql.named('''
UPDATE table_calls
SET finished_at = greatest(now(), called_at), finished_by = @account:uuid
WHERE id = @id:uuid AND finished_at IS NULL'''),
      parameters: {'id': id, 'account': accountId},
    );
    if (finished.affectedRows > 0) {
      return const Ok(true);
    }
    final known = await _database.execute(
      Sql.named('SELECT 1 FROM table_calls WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return known.isEmpty ? Err(_notFound) : const Ok(false);
  }
}

final _noTable = ApiError(
  code: .notFound,
  message: 'This code does not belong to a table any more.',
);
final _notFound = ApiError(code: .notFound, message: 'No such call.');

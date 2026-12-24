import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Reads and changes the venue's tables in Postgres.
class TableRepository(final Pool<void> _database) {
  /// Every table: by zone, starting with none, then by name.
  Future<TableListDto> list() async {
    final rows = await _database.execute(
      '''
SELECT id::text, name::text, zone::text, code,
  plan_x, plan_y, plan_width, plan_height, plan_shape
FROM venue_tables
ORDER BY zone COLLATE natural_order NULLS FIRST, name COLLATE natural_order, id''',
    );
    return TableListDto([
      for (final row in rows)
        TableDto(
          id: row[0]! as String,
          name: row[1]! as String,
          zone: row[2] as String?,
          code: TableCode(value: row[3]! as String),
          spot: spotFrom(row.sublist(4)),
        ),
    ]);
  }

  /// The spot in the columns `plan_x`, `plan_y`, `plan_width`, `plan_height`
  /// and `plan_shape`, or `null` for a table that is not on the plan.
  static TableSpot? spotFrom(List<Object?> columns) => switch (columns) {
    [
      final int x,
      final int y,
      final int width,
      final int height,
      final String shape,
    ] =>
      TableSpot(
        x: x,
        y: y,
        width: width,
        height: height,
        shape: .fromName(shape),
      ),
    _ => null,
  };

  /// The table with this [code].
  Future<ApiResult<GuestTableDto>> find(TableCode code) async {
    final rows = await _database.execute(
      Sql.named(
        'SELECT name::text, zone::text FROM venue_tables WHERE code = @code',
      ),
      parameters: {'code': code.value},
    );
    return rows.isEmpty
        ? Err(_notFound)
        : Ok(
            GuestTableDto(
              name: rows.single[0]! as String,
              zone: rows.single[1] as String?,
            ),
          );
  }

  /// Adds a table with this [code].
  Future<ApiResult<void>> add({
    required String name,
    required String? zone,
    required TableCode code,
  }) => _unlessTaken(() async {
    await _database.execute(
      Sql.named(
        'INSERT INTO venue_tables (name, zone, code) '
        'VALUES (@name:text, @zone:text, @code)',
      ),
      parameters: {'name': name, 'zone': zone, 'code': code.value},
    );
    return const Ok(null);
  });

  /// Changes the name and zone of a table.
  Future<ApiResult<void>> rename(
    String id, {
    required String name,
    required String? zone,
  }) => _unlessTaken(
    () => _changeOne(
      id,
      'UPDATE venue_tables SET name = @name:text, zone = @zone:text',
      {'name': name, 'zone': zone},
    ),
  );

  /// Puts tables on the floor plan, or takes them off where the spot is `null`.
  /// Leaves out those that do not exist.
  Future<void> setSpots(Map<String, TableSpot?> spots) =>
      _database.runTx((tx) async {
        // Everyone who locks more than one table does so in this order.
        final ids = spots.keys.where(isUuid).toList()..sort();
        for (final id in ids) {
          final spot = spots[id];
          await tx.execute(
            Sql.named('''
UPDATE venue_tables SET plan_x = @x:int2, plan_y = @y:int2,
  plan_width = @width:int2, plan_height = @height:int2, plan_shape = @shape:text
WHERE id = @id:uuid'''),
            parameters: {
              'id': id,
              'x': spot?.x,
              'y': spot?.y,
              'width': spot?.width,
              'height': spot?.height,
              'shape': spot?.shape.name,
            },
          );
        }
      });

  /// Gives a table another code.
  Future<ApiResult<void>> setCode(String id, TableCode code) => _changeOne(
    id,
    'UPDATE venue_tables SET code = @code',
    {'code': code.value},
  );

  /// Removes a table, unless it has an open bill.
  Future<ApiResult<void>> delete(String id) async {
    try {
      return await _changeOne(id, 'DELETE FROM venue_tables');
    } on ServerException catch (e) {
      if (e.constraintName != 'bills_open_table') {
        rethrow;
      }
      return Err(_inUse);
    }
  }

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

  static Future<ApiResult<void>> _unlessTaken(
    Future<ApiResult<void>> Function() change,
  ) async {
    try {
      return await change();
    } on UniqueViolationException catch (e) {
      if (e.constraintName != 'venue_tables_name_key') {
        rethrow;
      }
      return Err(_taken);
    }
  }
}

final _notFound = ApiError(code: .notFound, message: 'No such table.');
final _inUse = ApiError(
  code: .conflict,
  message: 'This table has an open bill.',
  fieldErrors: const {'bill': 'open'},
);
final _taken = ApiError(
  code: .conflict,
  message: 'There is already a table with this name in this zone.',
  fieldErrors: const {'name': 'taken'},
);

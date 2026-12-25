import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Stores in Postgres which code guests need to order at a table.
class VenueCodeRepository(final Pool<void> _database) {
  /// The code now. The first time, it makes one.
  Future<VenueCodeDto> load() async =>
      await read(_database) ?? await _save(.random(), keepOld: true);

  /// Replaces the code with a new one.
  Future<VenueCodeDto> renew() async {
    final old = await read(_database);
    return await _save(.random(other: old?.code), keepOld: false);
  }

  /// Stores [code], unless there is one already and [keepOld] is set. Returns
  /// the one that is there then.
  Future<VenueCodeDto> _save(VenueCode code, {required bool keepOld}) async {
    final rows = await _database.execute(
      Sql.named('''
INSERT INTO venue_code AS old (code) VALUES (@code:text)
ON CONFLICT (only_row) DO UPDATE SET
  code = CASE WHEN @keep:boolean THEN old.code ELSE excluded.code END,
  changed_at = CASE WHEN @keep:boolean THEN old.changed_at ELSE now() END
RETURNING code, changed_at'''),
      parameters: {'code': code.value, 'keep': keepOld},
    );
    return _dto(rows.single);
  }

  /// The code now, or `null` if nobody has asked for one yet.
  static Future<VenueCodeDto?> read(Session session) async {
    final rows = await session.execute(
      'SELECT code, changed_at FROM venue_code',
    );
    return rows.isEmpty ? null : _dto(rows.single);
  }

  static VenueCodeDto _dto(ResultRow row) => VenueCodeDto(
    code: VenueCode(row[0]! as String),
    changedAt: row[1]! as DateTime,
  );
}

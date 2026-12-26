import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/table_repository.dart';

/// Manages the venue's tables and the codes that guests scan. The account `by`
/// is who changes them.
class TableService(
  final TableRepository _tables, {

  /// Called after a table is new, has another name, zone or spot, or is gone,
  /// such as to tell the staff's screens.
  final void Function()? _onChanged,
}) {
  /// Every table, with its code.
  Future<TableListDto> list() => _tables.list();

  /// The table that a guest scanned.
  Future<ApiResult<GuestTableDto>> find(FindTableRequest request) =>
      _tables.find(request.code);

  /// Adds a table with a new code, or changes the name and zone of one.
  Future<ApiResult<void>> save(
    SaveTableRequest request, {
    required String by,
  }) async {
    final name = normalizeTableName(request.name);
    final typedZone = request.zone;
    final zone = typedZone == null ? null : normalizeTableName(typedZone);
    if (name == null || (typedZone != null && zone == null)) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Names can have up to $maxTableNameLength characters.',
          fieldErrors: {
            if (name == null) 'name': 'invalid',
            if (typedZone != null && zone == null) 'zone': 'invalid',
          },
        ),
      );
    }
    return switch (request.id) {
      null => _announced(
        await _tables.add(name: name, zone: zone, code: .random(), by: by),
      ),
      final id => _announced(
        await _tables.rename(id, name: name, zone: zone, by: by),
      ),
    };
  }

  /// Puts tables on the floor plan, or takes them off.
  Future<ApiResult<void>> savePlan(
    SavePlanRequest request, {
    required String by,
  }) async {
    if (!request.spots.values.nonNulls.every((spot) => spot.isOnPlan)) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'A table is too small, too large, or not on the plan.',
          fieldErrors: const {'spot': 'invalid'},
        ),
      );
    }
    await _tables.setSpots(request.spots, by: by);
    return _announced(const Ok(null));
  }

  /// Makes the printed code of a table useless, and gives it another one.
  Future<ApiResult<void>> renewCode(String id, {required String by}) =>
      _tables.setCode(id, .random(), by: by);

  /// Removes a table.
  Future<ApiResult<void>> delete(String id, {required String by}) async =>
      _announced(await _tables.delete(id, by: by));

  ApiResult<void> _announced(ApiResult<void> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }
}

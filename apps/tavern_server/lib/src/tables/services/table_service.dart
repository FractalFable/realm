import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/table_repository.dart';

/// Manages the venue's tables and the codes that guests scan.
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
  Future<ApiResult<void>> save(SaveTableRequest request) async {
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
        await _tables.add(name: name, zone: zone, code: .random()),
      ),
      final id => _announced(await _tables.rename(id, name: name, zone: zone)),
    };
  }

  /// Puts tables on the floor plan, or takes them off.
  Future<ApiResult<void>> savePlan(SavePlanRequest request) async {
    if (!request.spots.values.nonNulls.every((spot) => spot.isOnPlan)) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'A table is too small, too large, or not on the plan.',
          fieldErrors: const {'spot': 'invalid'},
        ),
      );
    }
    await _tables.setSpots(request.spots);
    return _announced(const Ok(null));
  }

  /// Makes the printed code of a table useless, and gives it another one.
  Future<ApiResult<void>> renewCode(String id) =>
      _tables.setCode(id, .random());

  /// Removes a table.
  Future<ApiResult<void>> delete(String id) async =>
      _announced(await _tables.delete(id));

  ApiResult<void> _announced(ApiResult<void> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }
}

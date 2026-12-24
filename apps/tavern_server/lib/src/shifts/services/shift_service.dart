import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/shift_repository.dart';

/// Plans who works when.
class ShiftService(final ShiftRepository _shifts) {
  /// Who works when during the seven days that [request] asks for.
  Future<ApiResult<ScheduleDto>> load(ScheduleRequest request) async =>
      _isInRange(request.firstDay)
      ? Ok(await _shifts.load(request.firstDay))
      : Err(_invalid('firstDay'));

  /// Adds or changes a shift.
  Future<ApiResult<void>> save(SaveShiftRequest request) async {
    final typedName = request.name;
    final name = typedName == null ? null : normalizeShiftName(typedName);
    if (typedName != null && name == null) {
      return Err(_invalid('name'));
    }
    if (!_isInRange(request.day)) {
      return Err(_invalid('day'));
    }
    return await _shifts.save(
      SaveShiftRequest(
        id: request.id,
        accountId: request.accountId,
        day: request.day,
        name: name,
        hours: request.hours,
      ),
    );
  }

  /// Removes a shift.
  Future<ApiResult<void>> delete(String id) => _shifts.delete(id);

  /// Adds or changes a kind of shift.
  Future<ApiResult<void>> saveType(SaveShiftTypeRequest request) async =>
      switch (normalizeShiftName(request.name)) {
        null => Err(_invalid('name')),
        final name => await _shifts.saveType(
          SaveShiftTypeRequest(
            id: request.id,
            name: name,
            hours: request.hours,
          ),
        ),
      };

  /// Removes a kind of shift.
  Future<ApiResult<void>> deleteType(String id) => _shifts.deleteType(id);

  /// Whether the database can store [day].
  static bool _isInRange(DateTime day) => day.year >= 2000 && day.year <= 9999;

  static ApiError _invalid(String field) => ApiError(
    code: .validationFailed,
    message: field == 'name'
        ? 'Names can have up to $maxShiftNameLength characters.'
        : 'Expected a date from the year 2000 on.',
    fieldErrors: {field: 'invalid'},
  );
}

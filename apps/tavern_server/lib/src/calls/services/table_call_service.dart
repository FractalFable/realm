import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/table_call_repository.dart';

/// Lets guests call the staff to their table.
class TableCallService(
  final TableCallRepository _calls, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,
}) {
  /// Calls the staff. Calling again before somebody came changes nothing.
  Future<ApiResult<void>> call(CallStaffRequest request) async =>
      _announced(await _calls.add(request.tableCode, request.kind));

  /// What a guest's table is still waiting for.
  Future<ApiResult<MyTableCallsDto>> mine(MyTableCallsRequest request) =>
      _calls.openAt(request.tableCode);

  /// Every call that nobody has finished yet.
  Future<TableCallListDto> open() => _calls.open();

  /// Finishes a call, for the staff member with this [accountId].
  Future<ApiResult<void>> finish(
    FinishTableCallRequest request, {
    required String accountId,
  }) async => _announced(await _calls.finish(request.id, accountId: accountId));

  /// Tells the others, if [result] says that something has changed.
  ApiResult<void> _announced(ApiResult<bool> result) {
    if (result.valueOrNull ?? false) {
      _onChanged?.call();
    }
    return result;
  }
}

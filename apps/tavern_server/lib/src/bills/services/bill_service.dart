import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/bill_repository.dart';

/// Shows staff the open bills, and takes payments for them.
class BillService(
  final BillRepository _bills, {

  /// Called after a payment is stored, such as to tell the staff's screens.
  final void Function()? _onPaid,
}) {
  /// Every bill that is not paid yet.
  Future<OpenBillsDto> open() => _bills.open();

  /// Records money that the staff member with this [accountId] took.
  Future<ApiResult<void>> pay(
    RecordPaymentRequest request, {
    required String accountId,
  }) async {
    final result = await _bills.pay(request, accountId: accountId);
    if (result.isOk) {
      _onPaid?.call();
    }
    return result;
  }
}

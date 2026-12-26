import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/bill_discount_repository.dart';
import '../repositories/bill_move_repository.dart';
import '../repositories/bill_repository.dart';
import '../repositories/payment_undo_repository.dart';
import '../repositories/refund_repository.dart';

/// Shows staff the open bills, takes payments for them, and moves them.
class BillService(
  final BillRepository _bills,
  final BillMoveRepository _moves,
  final PaymentUndoRepository _undos,
  final RefundRepository _refunds,
  final BillDiscountRepository _discounts, {

  /// Called after a payment is stored, such as to tell the staff's screens.
  final void Function()? _onPaid,

  /// Called after a payment was undone or refunded, which can also change what
  /// staff have to do about receipts.
  final void Function()? _onReversed,

  /// Called after orders have moved to another table, or cost something else.
  final void Function()? _onMoved,
}) {
  /// Every bill that is not paid yet.
  Future<OpenBillsDto> open() => _bills.open();

  /// Records money that the staff member with this [accountId] took.
  Future<ApiResult<void>> pay(
    RecordPaymentRequest request, {
    required String accountId,
  }) async =>
      _announced(await _bills.pay(request, accountId: accountId), _onPaid);

  /// The bills that are paid, the last one first.
  Future<PaidBillsDto> paid(PaidBillsRequest request) =>
      _bills.paid(after: request.after);

  /// Notes for [accountId] that a payment never happened.
  Future<ApiResult<void>> undoPayment(
    UndoPaymentRequest request, {
    required String accountId,
  }) async => _announced(
    await _undos.undo(request.paymentId, accountId: accountId),
    _onReversed,
  );

  /// Records money that a guest got back from [accountId].
  Future<ApiResult<void>> refund(
    RefundPaymentRequest request, {
    required String accountId,
  }) async => _announced(
    await _refunds.refund(request, accountId: accountId),
    _onReversed,
  );

  /// Notes that a guest has got their money back from [accountId].
  Future<ApiResult<void>> finishMoneyBack(
    String id, {
    required String accountId,
  }) async => _announced(
    await _bills.finishMoneyBack(id, accountId: accountId),
    _onPaid,
  );

  /// Makes lines of an open bill cost less, for [accountId].
  Future<ApiResult<void>> discount(
    DiscountBillRequest request, {
    required String accountId,
  }) async => _announced(
    await _discounts.discount(request, accountId: accountId),
    _onMoved,
  );

  /// Moves a whole bill to another table.
  Future<ApiResult<void>> moveBill(MoveToTableRequest request) async =>
      _announced(
        await _moves.moveBill(request.id, tableId: request.tableId),
        _onMoved,
      );

  /// Moves one order to the bill of another table.
  Future<ApiResult<void>> moveOrder(MoveToTableRequest request) async =>
      _announced(
        await _moves.moveOrder(request.id, tableId: request.tableId),
        _onMoved,
      );

  static ApiResult<void> _announced(
    ApiResult<void> result,
    void Function()? announce,
  ) {
    if (result.isOk) {
      announce?.call();
    }
    return result;
  }
}

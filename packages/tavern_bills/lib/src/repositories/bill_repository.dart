import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as api;
import 'package:tavern_protocol/tavern_protocol.dart';

/// What staff do with bills.
abstract interface class BillRepository {
  /// Fetches every open bill, and the tables that bills can move to.
  Future<ApiResult<OpenBillsDto>> fetch();

  /// Records money that a guest has paid. The same key never counts twice.
  Future<ApiResult<void>> pay(RecordPaymentRequest request);

  /// Moves a bill to another table, where it joins the open one if there is.
  Future<ApiResult<void>> moveBill(String id, String tableId);

  /// Moves one order to the bill of another table.
  Future<ApiResult<void>> moveOrder(String id, String tableId);

  /// Takes something off an order. The same request never removes twice.
  Future<ApiResult<void>> removeItem(RemoveOrderItemRequest request);

  /// Sets the discount on some of a bill. The same request changes nothing
  /// twice.
  Future<ApiResult<void>> discount(DiscountBillRequest request);

  /// Says that a guest has got back the money with this [id].
  Future<ApiResult<void>> finishMoneyBack(String id);

  /// Fetches some paid bills: the newest, or those before the bill [after].
  Future<ApiResult<PaidBillsDto>> fetchPaid({String? after});

  /// Says that the payment with this [id] never happened.
  Future<ApiResult<void>> undoPayment(int id);

  /// Records money that a guest got back. The same key never counts twice.
  Future<ApiResult<void>> refund(RefundPaymentRequest request);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Whether [error] is the server's own answer to a payment or a refund, so that
/// nothing is recorded.
///
/// The server names the reason in the field errors. Without them it can be a
/// proxy, or an error that came after the money counted.
bool isRefusal(ApiError error) =>
    error.fieldErrors.isNotEmpty &&
    const {
      ApiErrorCode.conflict,
      ApiErrorCode.notFound,
      ApiErrorCode.validationFailed,
    }.contains(error.code);

/// Talks to the Tavern server.
final class ApiBillRepository implements BillRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiBillRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<OpenBillsDto>> fetch() =>
      _api.call(getOpenBills, const EmptyPayload());

  @override
  Future<ApiResult<void>> pay(RecordPaymentRequest request) =>
      _api.call(recordPayment, request);

  @override
  Future<ApiResult<void>> moveBill(String id, String tableId) =>
      _api.call(api.moveBill, MoveToTableRequest(id, tableId: tableId));

  @override
  Future<ApiResult<void>> moveOrder(String id, String tableId) =>
      _api.call(api.moveOrder, MoveToTableRequest(id, tableId: tableId));

  @override
  Future<ApiResult<void>> removeItem(RemoveOrderItemRequest request) =>
      _api.call(removeOrderItem, request);

  @override
  Future<ApiResult<void>> discount(DiscountBillRequest request) =>
      _api.call(discountBill, request);

  @override
  Future<ApiResult<void>> finishMoneyBack(String id) =>
      _api.call(api.finishMoneyBack, FinishMoneyBackRequest(id));

  @override
  Future<ApiResult<PaidBillsDto>> fetchPaid({String? after}) =>
      _api.call(getPaidBills, PaidBillsRequest(after: after));

  @override
  Future<ApiResult<void>> undoPayment(int id) =>
      _api.call(api.undoPayment, UndoPaymentRequest(id));

  @override
  Future<ApiResult<void>> refund(RefundPaymentRequest request) =>
      _api.call(refundPayment, request);

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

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

  /// Says that a guest has got back the money with this [id].
  Future<ApiResult<void>> finishMoneyBack(String id);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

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
  Future<ApiResult<void>> finishMoneyBack(String id) =>
      _api.call(api.finishMoneyBack, FinishMoneyBackRequest(id));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

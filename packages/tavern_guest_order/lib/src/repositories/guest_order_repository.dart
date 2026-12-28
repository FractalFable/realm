import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as protocol;

/// What a guest can do from their table.
abstract interface class GuestOrderRepository {
  /// Finds the table of a scanned code.
  Future<ApiResult<GuestTableDto>> findTable(TableCode code);

  /// Asks whether guests can order without a table now.
  Future<ApiResult<TakeawayDto>> fetchTakeaway();

  /// Places an order. Sending the same one again is safe.
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest request);

  /// Fetches the orders that belong to [tokens].
  Future<ApiResult<OrderListDto>> fetch(List<OrderToken> tokens);

  /// Calls the staff to the table. Doing so again is one call.
  Future<ApiResult<void>> callStaff(TableCode code, TableCallKind kind);

  /// Fetches what the table has called for, and nobody has finished yet.
  Future<ApiResult<MyTableCallsDto>> fetchCalls(TableCode code);

  /// Fetches the bill of the newest order that belongs to [tokens].
  Future<ApiResult<MyBillDto>> fetchBill(List<OrderToken> tokens);

  /// Prepares the page where the guest pays that bill.
  Future<ApiResult<StartedOnlinePaymentDto>> startPayment(
    StartOnlinePaymentRequest request,
  );

  /// Fetches the key that the browser needs to hear about orders.
  Future<ApiResult<PushKeyDto>> fetchNoticeKey();

  /// Tells this browser when its takeaway orders are ready.
  Future<ApiResult<void>> startNotices(OrderNoticesRequest request);

  /// Says nothing more about the orders that belong to [tokens].
  Future<ApiResult<void>> stopNotices(List<OrderToken> tokens);
}

/// Talks to the Tavern server.
final class ApiGuestOrderRepository implements GuestOrderRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiGuestOrderRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<GuestTableDto>> findTable(TableCode code) =>
      _api.call(protocol.findTable, FindTableRequest(code));

  @override
  Future<ApiResult<TakeawayDto>> fetchTakeaway() =>
      _api.call(getTakeaway, const EmptyPayload());

  @override
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest request) =>
      _api.call(placeOrder, request);

  @override
  Future<ApiResult<OrderListDto>> fetch(List<OrderToken> tokens) =>
      _api.call(getMyOrders, MyOrdersRequest(tokens));

  @override
  Future<ApiResult<void>> callStaff(TableCode code, TableCallKind kind) => _api
      .call(protocol.callStaff, CallStaffRequest(tableCode: code, kind: kind));

  @override
  Future<ApiResult<MyTableCallsDto>> fetchCalls(TableCode code) =>
      _api.call(getMyTableCalls, MyTableCallsRequest(code));

  @override
  Future<ApiResult<MyBillDto>> fetchBill(List<OrderToken> tokens) =>
      _api.call(getMyBill, MyOrdersRequest(tokens));

  @override
  Future<ApiResult<StartedOnlinePaymentDto>> startPayment(
    StartOnlinePaymentRequest request,
  ) => _api.call(
    startOnlinePayment,
    request,
    // The server asks the payment service up to four questions first.
    timeout: const Duration(seconds: 75),
  );

  @override
  Future<ApiResult<PushKeyDto>> fetchNoticeKey() =>
      _api.call(getOrderNoticeKey, const EmptyPayload());

  @override
  Future<ApiResult<void>> startNotices(OrderNoticesRequest request) =>
      _api.call(startOrderNotices, request);

  @override
  Future<ApiResult<void>> stopNotices(List<OrderToken> tokens) =>
      _api.call(stopOrderNotices, MyOrdersRequest(tokens));
}

/// Keeps orders in memory. For tests and previews.
class FakeGuestOrderRepository implements GuestOrderRepository {
  /// Creates a fake for the table [table].
  FakeGuestOrderRepository({
    this.table = const GuestTableDto(name: '12', zone: 'Terrace'),
  });

  /// The only table, whatever the code is.
  final GuestTableDto table;

  /// Whether guests can order without a table now.
  TakeawayDto takeaway = const TakeawayDto(isVenueOpen: true, isPaused: false);

  /// Every order that came in, by its token.
  final Map<OrderToken, OrderDto> orders = {};

  /// Every request that came in.
  final List<PlaceOrderRequest> requests = [];

  /// What the table has called the staff for.
  final Set<TableCallKind> calls = {};

  /// The errors for the next requests about the table or orders.
  final List<ApiError> errors = [];

  /// The errors for the next requests about [calls].
  final List<ApiError> callErrors = [];

  /// The bill of the table.
  GuestBillDto? bill;

  /// Every payment that somebody started.
  final List<StartOnlinePaymentRequest> payments = [];

  /// The errors for the next requests about [bill] and [payments].
  final List<ApiError> billErrors = [];

  /// The key for notifications, or `null` if this server sends none.
  String? noticeKey;

  /// What the server knows about who wants notifications, or `null`.
  OrderNoticesRequest? notices;

  /// The errors for the next requests about [noticeKey] and [notices].
  final List<ApiError> noticeErrors = [];

  /// Whether the next order or call arrives although its answer is an error.
  bool losesAnswer = false;

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  Future<ApiResult<T>> _answer<T>(
    T Function() run, [
    List<ApiError>? otherErrors,
  ]) async {
    final errors = otherErrors ?? this.errors;
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<GuestTableDto>> findTable(TableCode code) =>
      _answer(() => table);

  @override
  Future<ApiResult<TakeawayDto>> fetchTakeaway() => _answer(() => takeaway);

  @override
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest request) {
    requests.add(request);
    OrderDto store() => orders[request.token] ??= OrderDto(
      id: 'o${orders.length + 1}',
      number: orders.length + 1,
      table: switch (request.pickupName) {
        final name? => GuestTableDto(name: name, zone: null, isTakeaway: true),
        null => table,
      },
      status: .placed,
      placedAt: DateTime.now(),
      lines: [
        for (final item in request.items)
          OrderLineDto(
            name: LocalizedText({'en': item.itemId}),
            quantity: item.quantity,
            unitPrice: Money(
              minorUnits: 100,
              currencyCode: request.expectedTotal.currencyCode,
            ),
          ),
      ],
      note: request.note,
      total: request.expectedTotal,
    );
    if (losesAnswer) {
      losesAnswer = false;
      store();
    }
    return _answer(store);
  }

  @override
  Future<ApiResult<OrderListDto>> fetch(List<OrderToken> tokens) => _answer(
    () => OrderListDto([
      for (final MapEntry(key: token, value: order) in orders.entries)
        if (tokens.contains(token)) order,
    ]),
  );

  @override
  Future<ApiResult<void>> callStaff(TableCode code, TableCallKind kind) {
    if (losesAnswer) {
      losesAnswer = false;
      calls.add(kind);
    }
    return _answer<void>(() => calls.add(kind), callErrors);
  }

  @override
  Future<ApiResult<MyTableCallsDto>> fetchCalls(TableCode code) =>
      _answer(() => MyTableCallsDto(calls), callErrors);

  @override
  Future<ApiResult<MyBillDto>> fetchBill(List<OrderToken> tokens) =>
      _answer(() => MyBillDto(bill), billErrors);

  @override
  Future<ApiResult<StartedOnlinePaymentDto>> startPayment(
    StartOnlinePaymentRequest request,
  ) {
    payments.add(request);
    return _answer(
      () => StartedOnlinePaymentDto(Uri.https('example.com', '/pay')),
      billErrors,
    );
  }

  @override
  Future<ApiResult<PushKeyDto>> fetchNoticeKey() =>
      _answer(() => PushKeyDto(noticeKey), noticeErrors);

  @override
  Future<ApiResult<void>> startNotices(OrderNoticesRequest request) =>
      _answer<void>(() => notices = request, noticeErrors);

  @override
  Future<ApiResult<void>> stopNotices(List<OrderToken> tokens) =>
      _answer<void>(() => notices = null, noticeErrors);
}

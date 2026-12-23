import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as protocol;

/// What a guest can do from their table.
abstract interface class GuestOrderRepository {
  /// Finds the table of a scanned code.
  Future<ApiResult<GuestTableDto>> findTable(TableCode code);

  /// Places an order. Sending the same one again is safe.
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest request);

  /// Fetches the orders that belong to [tokens].
  Future<ApiResult<OrderListDto>> fetch(List<OrderToken> tokens);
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
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest request) =>
      _api.call(placeOrder, request);

  @override
  Future<ApiResult<OrderListDto>> fetch(List<OrderToken> tokens) =>
      _api.call(getMyOrders, MyOrdersRequest(tokens));
}

/// Keeps orders in memory. For tests and previews.
class FakeGuestOrderRepository implements GuestOrderRepository {
  /// Creates a fake for the table [table].
  FakeGuestOrderRepository({
    this.table = const GuestTableDto(name: '12', zone: 'Terrace'),
  });

  /// The only table, whatever the code is.
  final GuestTableDto table;

  /// Every order that came in, by its token.
  final Map<OrderToken, OrderDto> orders = {};

  /// Every request that came in.
  final List<PlaceOrderRequest> requests = [];

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Whether the next order arrives although its answer is an error.
  bool losesAnswer = false;

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<GuestTableDto>> findTable(TableCode code) =>
      _answer(() => table);

  @override
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest request) {
    requests.add(request);
    OrderDto store() => orders[request.token] ??= OrderDto(
      id: 'o${orders.length + 1}',
      number: orders.length + 1,
      table: table,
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
}

import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// What staff do with orders.
abstract interface class OrderBoardRepository {
  /// Fetches every order that somebody still has to do something about, oldest
  /// first.
  Future<ApiResult<OrderListDto>> fetch();

  /// Moves an order on.
  Future<ApiResult<void>> setStatus(String id, OrderStatus status);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiOrderBoardRepository implements OrderBoardRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiOrderBoardRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<OrderListDto>> fetch() =>
      _api.call(getOpenOrders, const EmptyPayload());

  @override
  Future<ApiResult<void>> setStatus(String id, OrderStatus status) =>
      _api.call(setOrderStatus, SetOrderStatusRequest(id, status: status));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps orders in memory. For tests and previews.
class FakeOrderBoardRepository implements OrderBoardRepository {
  /// Creates a fake with [orders].
  FakeOrderBoardRepository([this.orders = const []]);

  /// The open orders as they are now.
  List<OrderDto> orders;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the orders were fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Says that orders have changed, as the server does.
  void sayChanged() => say(
    LiveReceived(
      LiveEvent(
        type: ordersChangedEvent,
        eventId: '1',
        occurredAt: DateTime.now(),
      ),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final value = error == null ? run() : null;
    await delay;
    return error == null ? Ok(value as T) : Err(error);
  }

  @override
  Future<ApiResult<OrderListDto>> fetch() {
    fetches++;
    return _answer(() => OrderListDto(orders));
  }

  @override
  Future<ApiResult<void>> setStatus(String id, OrderStatus status) =>
      _answer<void>(() {
        orders = [
          for (final order in orders)
            if (order.id != id)
              order
            else if (!status.isFinal)
              order.withStatus(status),
        ];
      });

  @override
  Stream<LiveSignal> listen() => _live.stream;
}

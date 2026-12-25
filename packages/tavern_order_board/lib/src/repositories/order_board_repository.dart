import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as protocol;

/// What staff do with orders, and with guests who call them.
abstract interface class OrderBoardRepository {
  /// Fetches every order that somebody still has to do something about, oldest
  /// first.
  Future<ApiResult<OrderListDto>> fetch();

  /// Moves an order on.
  Future<ApiResult<void>> setStatus(String id, OrderStatus status);

  /// Fetches every open call from a table, oldest first.
  Future<ApiResult<TableCallListDto>> fetchCalls();

  /// Takes a call off the list. Also fine if a colleague was faster.
  Future<ApiResult<void>> finishCall(String id);

  /// Asks whether guests can order without a table now.
  Future<ApiResult<TakeawayDto>> fetchTakeaway();

  /// Pauses takeaway, or takes orders again.
  Future<ApiResult<TakeawayDto>> pauseTakeaway({required bool isPaused});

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
  Future<ApiResult<TableCallListDto>> fetchCalls() =>
      _api.call(getOpenTableCalls, const EmptyPayload());

  @override
  Future<ApiResult<void>> finishCall(String id) =>
      _api.call(finishTableCall, FinishTableCallRequest(id));

  @override
  Future<ApiResult<TakeawayDto>> fetchTakeaway() =>
      _api.call(getTakeaway, const EmptyPayload());

  @override
  Future<ApiResult<TakeawayDto>> pauseTakeaway({required bool isPaused}) => _api
      .call(protocol.pauseTakeaway, PauseTakeawayRequest(isPaused: isPaused));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps orders in memory. For tests and previews.
class FakeOrderBoardRepository implements OrderBoardRepository {
  /// Creates a fake with [orders] and [calls].
  FakeOrderBoardRepository([this.orders = const [], this.calls = const []]);

  /// The open orders as they are now.
  List<OrderDto> orders;

  /// The guests who are waiting for somebody now.
  List<TableCallDto> calls;

  /// The errors for the next requests about orders, whatever they are.
  final List<ApiError> errors = [];

  /// Whether guests can order without a table now.
  TakeawayDto takeaway = const TakeawayDto(isVenueOpen: true, isPaused: false);

  /// The errors for the next requests about [takeaway].
  final List<ApiError> takeawayErrors = [];

  /// The errors for the next requests about [calls].
  final List<ApiError> callErrors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the orders were fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Says that orders have changed, or what [type] is about, like the server.
  void sayChanged([String type = ordersChangedEvent]) => say(
    LiveReceived(
      LiveEvent(type: type, eventId: '1', occurredAt: DateTime.now()),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(
    T Function() run, [
    List<ApiError>? otherErrors,
  ]) async {
    final errors = otherErrors ?? this.errors;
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
  Future<ApiResult<TableCallListDto>> fetchCalls() =>
      _answer(() => TableCallListDto(calls), callErrors);

  @override
  Future<ApiResult<void>> finishCall(String id) => _answer<void>(
    () => calls = [
      for (final call in calls)
        if (call.id != id) call,
    ],
    callErrors,
  );

  @override
  Future<ApiResult<TakeawayDto>> fetchTakeaway() =>
      _answer(() => takeaway, takeawayErrors);

  @override
  Future<ApiResult<TakeawayDto>> pauseTakeaway({required bool isPaused}) =>
      _answer(
        () => takeaway = TakeawayDto(
          isVenueOpen: takeaway.isVenueOpen,
          isPaused: isPaused,
        ),
        takeawayErrors,
      );

  @override
  Stream<LiveSignal> listen() => _live.stream;
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/order_board_repository.dart';

/// What the board shows.
@immutable
class OrderBoard {
  /// Creates a board. Without [orders], it is still loading.
  OrderBoard({
    List<OrderDto>? orders,
    List<TableCallDto>? calls,
    this.isLive = false,
    this.error,
    Set<String> moving = const {},
  }) : orders = orders == null ? null : List.unmodifiable(orders),
       calls = calls == null ? null : List.unmodifiable(calls),
       moving = Set.unmodifiable(moving);

  /// The open orders, oldest first, or `null` if they never arrived.
  final List<OrderDto>? orders;

  /// The guests who want somebody to come, oldest first, or `null` if this
  /// never arrived.
  final List<TableCallDto>? calls;

  /// Whether changes arrive at once. If not, the board asks now and then.
  final bool isLive;

  /// Why the last fetch failed. The [orders] or [calls] can then be out of
  /// date.
  final ApiError? error;

  /// The ids of the orders and calls that somebody here is changing right now.
  final Set<String> moving;

  /// How many orders nobody has looked at yet.
  int get newOrders =>
      orders?.where((order) => order.status == .placed).length ?? 0;

  /// How many things nobody has looked at yet: new orders and open calls.
  int get waiting => newOrders + (calls?.length ?? 0);

  @override
  bool operator ==(Object other) =>
      other is OrderBoard &&
      other.isLive == isLive &&
      other.error == error &&
      listEquals(other.orders, orders) &&
      listEquals(other.calls, calls) &&
      other.moving.length == moving.length &&
      other.moving.containsAll(moving);

  @override
  int get hashCode => Object.hash(
    isLive,
    error,
    Object.hashAll(orders ?? const []),
    Object.hashAll(calls ?? const []),
    Object.hashAllUnordered(moving),
  );
}

/// Keeps the board up to date, moves orders on, and finishes calls.
class OrderBoardCubit extends Cubit<OrderBoard> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onArrival] when orders or calls arrive while the board is open.
  /// It calls [onRefused] when the server says that this person may not do
  /// something.
  OrderBoardCubit(
    this._repository, {
    required this.onArrival,
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(OrderBoard());

  final OrderBoardRepository _repository;

  /// Called when at least one new order or call has arrived.
  final void Function() onArrival;

  /// Called after a 401 or 403.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;

  /// The orders and calls that have been on the board, so that each one rings
  /// once.
  final Set<String> _seen = {};

  /// The orders that have arrived during [quietly], or `null` outside of it.
  Set<String>? _held;
  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// Fetches orders and calls, and listens for changes until the cubit closes.
  void start() {
    unawaited(refresh());
    _setLive(false);
    _signals ??= _repository.listen().listen((signal) {
      switch (signal) {
        case LiveConnected():
          _setLive(true);
          unawaited(refresh());
        case LiveLost():
          _setLive(false);
        case LiveReceived(:final event):
          if (event.type
              case ordersChangedEvent ||
                  tableCallsChangedEvent ||
                  tablesChangedEvent) {
            unawaited(refresh());
          }
      }
    });
  }

  void _setLive(bool isLive) {
    if (isLive) {
      _poll?.cancel();
      _poll = null;
    } else {
      _poll ??= Timer.periodic(pollEvery, (_) => unawaited(refresh()));
    }
    _emit(isLive: isLive);
  }

  /// Fetches orders and calls. If it is fetching already, it does so once more
  /// after that, because the answer on its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final (orders, calls) = await (
        _repository.fetch(),
        _repository.fetchCalls(),
      ).wait;
      if (!isClosed) {
        _take(orders, calls);
      }
    }
  }

  /// Shows what arrived, and keeps the rest.
  void _take(
    ApiResult<OrderListDto> orders,
    ApiResult<TableCallListDto> calls,
  ) {
    final OrderBoard(orders: oldOrders, calls: oldCalls) = state;
    final newOrders = orders.valueOrNull?.orders;
    final newCalls = calls.valueOrNull?.calls;
    // No short cut: every order and call has to be noted.
    final arrivedOrders = [
      for (final order in newOrders ?? const <OrderDto>[])
        if (_seen.add(order.id) && order.status == .placed) order,
    ];
    final arrivedCalls = [
      for (final call in newCalls ?? const <TableCallDto>[])
        if (_seen.add(call.id)) call,
    ];
    final error = orders.errorOrNull ?? calls.errorOrNull;
    emit(
      OrderBoard(
        orders: newOrders ?? oldOrders,
        calls: newCalls ?? oldCalls,
        isLive: state.isLive,
        error: error,
        moving: state.moving,
      ),
    );
    if (oldOrders != null) {
      _held?.addAll(arrivedOrders.map((order) => order.id));
    }
    if ((oldOrders != null && _held == null && arrivedOrders.isNotEmpty) ||
        (oldCalls != null && arrivedCalls.isNotEmpty)) {
      onArrival();
    }
    if (error != null) {
      _checkRefused(error);
    }
  }

  /// Runs [take], which orders for guests at a table. That order does not call
  /// [onArrival], because whoever took it knows. Others that arrive meanwhile
  /// do so after it.
  Future<ApiResult<OrderDto>> quietly(
    Future<ApiResult<OrderDto>> Function() take,
  ) async {
    if (_held != null) {
      return await take();
    }
    final held = _held = {};
    final ApiResult<OrderDto> result;
    try {
      result = await take();
    } finally {
      _held = null;
    }
    if (result.valueOrNull case final order?) {
      _seen.add(order.id);
      held.remove(order.id);
    }
    if (!isClosed && held.isNotEmpty) {
      onArrival();
    }
    return result;
  }

  /// Moves [order] to [status]. Returns why that failed, or `null`.
  Future<ApiError?> move(OrderDto order, OrderStatus status) =>
      _change(order.id, () => _repository.setStatus(order.id, status));

  /// Finishes [call]. Returns why that failed, or `null`.
  Future<ApiError?> finish(TableCallDto call) async {
    final error = await _change(call.id, () => _repository.finishCall(call.id));
    // Its table was deleted, so nobody is waiting any more.
    return error?.code == .notFound ? null : error;
  }

  Future<ApiError?> _change(
    String id,
    Future<ApiResult<void>> Function() run,
  ) async {
    if (state.moving.contains(id)) {
      return null;
    }
    _emit(moving: {...state.moving, id});
    final result = await run();
    if (isClosed) {
      return null;
    }
    // Also after an error: a colleague may have been faster, or only the answer
    // got lost.
    await refresh();
    if (isClosed) {
      return null;
    }
    _emit(moving: state.moving.difference({id}));
    final error = result.errorOrNull;
    if (error != null) {
      _checkRefused(error);
    }
    return error;
  }

  void _checkRefused(ApiError error) {
    if (error.code == .unauthorized || error.code == .forbidden) {
      onRefused();
    }
  }

  /// Changes a part of the state, and keeps the rest.
  void _emit({bool? isLive, Set<String>? moving}) => emit(
    OrderBoard(
      orders: state.orders,
      calls: state.calls,
      isLive: isLive ?? state.isLive,
      error: state.error,
      moving: moving ?? state.moving,
    ),
  );

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}

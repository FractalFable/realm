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
    this.isLive = false,
    this.error,
    Set<String> moving = const {},
  }) : orders = orders == null ? null : List.unmodifiable(orders),
       moving = Set.unmodifiable(moving);

  /// The open orders, oldest first, or `null` if they never arrived.
  final List<OrderDto>? orders;

  /// Whether changes arrive at once. If not, the board asks now and then.
  final bool isLive;

  /// Why the last fetch failed. The [orders] can then be out of date.
  final ApiError? error;

  /// The ids of the orders that somebody here is moving on right now.
  final Set<String> moving;

  /// How many orders nobody has looked at yet.
  int get newOrders =>
      orders?.where((order) => order.status == .placed).length ?? 0;

  @override
  bool operator ==(Object other) =>
      other is OrderBoard &&
      other.isLive == isLive &&
      other.error == error &&
      listEquals(other.orders, orders) &&
      other.moving.length == moving.length &&
      other.moving.containsAll(moving);

  @override
  int get hashCode => Object.hash(
    isLive,
    error,
    Object.hashAll(orders ?? const []),
    Object.hashAllUnordered(moving),
  );
}

/// Keeps the board up to date, and moves orders on.
class OrderBoardCubit extends Cubit<OrderBoard> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onNewOrder] when orders arrive while the board is open, and
  /// [onRefused] when the server says that this person may not do something.
  OrderBoardCubit(
    this._repository, {
    required this.onNewOrder,
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(OrderBoard());

  final OrderBoardRepository _repository;

  /// Called when at least one new order has arrived.
  final void Function() onNewOrder;

  /// Called after a 401 or 403.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;

  /// The orders that have been on the board, so that each one rings once.
  final Set<String> _seen = {};
  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// Fetches the orders, and listens for changes until the cubit closes.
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
          if (event.type == ordersChangedEvent) {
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

  /// Fetches the orders. If it is fetching already, it does so once more after
  /// that, because the answer on its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      if (!isClosed) {
        _take(result);
      }
    }
  }

  void _take(ApiResult<OrderListDto> result) {
    switch (result) {
      case Ok(value: OrderListDto(:final orders)):
        final isFirst = state.orders == null;
        // No short cut: every order has to be noted.
        final arrived = [
          for (final order in orders)
            if (_seen.add(order.id) && order.status == .placed) order,
        ];
        emit(
          OrderBoard(
            orders: orders,
            isLive: state.isLive,
            moving: state.moving,
          ),
        );
        if (!isFirst && arrived.isNotEmpty) {
          onNewOrder();
        }
      case Err(:final error):
        _emit(error: error);
        _checkRefused(error);
    }
  }

  /// Moves [order] to [status]. Returns why that failed, or `null`.
  Future<ApiError?> move(OrderDto order, OrderStatus status) async {
    if (state.moving.contains(order.id)) {
      return null;
    }
    _emit(moving: {...state.moving, order.id});
    final result = await _repository.setStatus(order.id, status);
    if (isClosed) {
      return null;
    }
    // Also after an error: a colleague may have been faster, or only the answer
    // got lost.
    await refresh();
    if (isClosed) {
      return null;
    }
    _emit(moving: state.moving.difference({order.id}));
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
  void _emit({bool? isLive, ApiError? error, Set<String>? moving}) => emit(
    OrderBoard(
      orders: state.orders,
      isLive: isLive ?? state.isLive,
      error: error ?? state.error,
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

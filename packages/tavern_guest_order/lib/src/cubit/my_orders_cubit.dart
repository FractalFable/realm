import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/guest_order_repository.dart';
import '../storage/order_token_store.dart';

/// The guest's own orders, newest first. It asks the server again every
/// [interval] while something can still happen to one of them.
class MyOrdersCubit extends Cubit<List<OrderDto>> {
  /// Creates a cubit without orders; call [refresh].
  MyOrdersCubit(
    this._repository,
    this._tokens, {
    this.interval = const Duration(seconds: 15),
    this._clock = DateTime.now,
  }) : super(const []);

  final GuestOrderRepository _repository;
  final OrderTokenStore _tokens;
  final DateTime Function() _clock;

  /// How long to wait between two questions.
  final Duration interval;

  /// How long an order that is done stays on the page.
  static const keepFor = Duration(hours: 3);

  Timer? _next;
  int _latestFetch = 0;

  /// Shows a new [order] at once, and then asks for all of them.
  void add(OrderDto order) {
    if (!isClosed) {
      _show([order, ...state.where((old) => old.id != order.id)]);
      unawaited(refresh()); // An answer from before does not have it.
    }
  }

  /// Asks the server how the orders are doing. After an error, the last ones
  /// stay, and it tries again later.
  Future<void> refresh() async {
    _next?.cancel();
    final tokens = _tokens.load();
    if (tokens.isEmpty || isClosed) {
      return;
    }
    final thisFetch = ++_latestFetch;
    final result = await _repository.fetch(tokens);
    if (isClosed || thisFetch != _latestFetch) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        final now = _clock();
        _show([
          for (final order in value.orders.reversed)
            if (!order.status.isFinal ||
                now.difference(order.placedAt) < keepFor)
              order,
        ]);
      case Err():
        _schedule();
    }
  }

  void _show(List<OrderDto> orders) {
    emit(List.unmodifiable(orders));
    _next?.cancel();
    if (orders.any((order) => !order.status.isFinal)) {
      _schedule();
    }
  }

  void _schedule() => _next = Timer(interval, () => unawaited(refresh()));

  @override
  Future<void> close() {
    _next?.cancel();
    return super.close();
  }
}

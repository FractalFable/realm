import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/stock_repository.dart';

/// What is known about the stock.
@immutable
sealed class StockState {
  const StockState();
}

/// The stock is on its way.
final class StockLoading extends StockState {
  /// Creates a loading state.
  const StockLoading();
}

/// The stock never arrived.
final class StockFailure extends StockState {
  /// Creates a failure caused by [error].
  const StockFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is StockFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The stock as the server last told it.
final class StockReady extends StockState {
  /// Creates a ready state.
  const StockReady(this.stock, {this.staleBecause});

  /// Everything that the venue counts.
  final StockListDto stock;

  /// Why the last fetch failed, if it did. The [stock] can then be out of date.
  final ApiError? staleBecause;

  @override
  bool operator ==(Object other) =>
      other is StockReady &&
      other.stock == stock &&
      other.staleBecause == staleBecause;

  @override
  int get hashCode => Object.hash(stock, staleBecause);
}

/// Keeps the stock up to date, and changes it on the server.
class StockCubit extends Cubit<StockState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  StockCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(const StockLoading());

  final StockRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// Fetches the stock, and listens for changes until the cubit closes.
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
          // Orders take from the stock.
          if (event.type == stockChangedEvent ||
              event.type == ordersChangedEvent) {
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
  }

  /// Tries again after a failure.
  Future<void> retry() {
    emit(const StockLoading());
    return refresh();
  }

  /// Fetches the stock. If it is fetching already, it does so once more after
  /// that, because the answer on its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch();
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      _reportRefusal(result); // Also after the person has left this section.
      if (!isClosed) {
        emit(switch ((result, state)) {
          (Ok(:final value), _) => StockReady(value),
          // Better old numbers than none.
          (Err(:final error), StockReady(:final stock)) => StockReady(
            stock,
            staleBecause: error,
          ),
          (Err(:final error), _) => StockFailure(error),
        });
      }
    }
    _fetching = null; // Here, so that no call falls between the two.
  }

  /// Fetches the menu, to choose from it what takes from the stock.
  Future<ApiResult<MenuDto>> loadMenu() async {
    final result = await _repository.fetchMenu();
    _reportRefusal(result);
    return result;
  }

  /// Makes a change with [send], and then fetches the stock.
  Future<ApiResult<void>> change(
    Future<ApiResult<void>> Function(StockRepository repository) send,
  ) async {
    final result = await send(_repository);
    if (!_reportRefusal(result) && !isClosed) {
      // Also after an error: the stock may be out of date, and that is why.
      await refresh();
    }
    return result;
  }

  bool _reportRefusal(ApiResult<Object?> result) {
    final isRefused = switch (result.errorOrNull?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    if (isRefused) {
      onRefused();
    }
    return isRefused;
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}

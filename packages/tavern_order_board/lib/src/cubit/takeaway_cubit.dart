import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/order_board_repository.dart';

/// What is known about takeaway.
@immutable
sealed class TakeawayState {
  const TakeawayState();
}

/// The answer is on its way.
final class TakeawayLoading extends TakeawayState {
  /// Creates a loading state.
  const TakeawayLoading();
}

/// The server gave no answer. What was true before may be wrong by now, so it
/// is not shown.
final class TakeawayFailure extends TakeawayState {
  /// Creates the state.
  const TakeawayFailure();
}

/// Guests can order or not, as [takeaway] says.
final class TakeawayReady extends TakeawayState {
  /// Creates a ready state.
  const TakeawayReady(this.takeaway, {this.isChanging = false});

  /// How it is now.
  final TakeawayDto takeaway;

  /// Whether somebody here is pausing it, or ending the pause, right now.
  final bool isChanging;

  @override
  bool operator ==(Object other) =>
      other is TakeawayReady &&
      other.takeaway == takeaway &&
      other.isChanging == isChanging;

  @override
  int get hashCode => Object.hash(takeaway, isChanging);
}

/// Knows whether guests can order without a table, and pauses that.
class TakeawayCubit extends Cubit<TakeawayState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  TakeawayCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 30),
  }) : super(const TakeawayLoading());

  final OrderBoardRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// How often it asks, also with a live connection: nobody sends an event when
  /// the venue closes.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  int _latest = 0;
  bool _isChanging = false;

  /// Asks the server, and goes on until the cubit closes.
  void start() {
    unawaited(refresh());
    _poll ??= Timer.periodic(pollEvery, (_) => unawaited(refresh()));
    _signals ??= _repository.listen().listen((signal) {
      if (signal
          case LiveConnected() ||
              LiveReceived(event: LiveEvent(type: takeawayChangedEvent))) {
        unawaited(refresh());
      }
    });
  }

  /// Asks the server how it is now.
  Future<void> refresh() async {
    final request = ++_latest;
    final result = await _repository.fetchTakeaway();
    // An answer from before the last change would bring the old state back.
    if (!isClosed && request == _latest) {
      emit(switch (result) {
        Ok(:final value) => TakeawayReady(value, isChanging: _isChanging),
        Err() => const TakeawayFailure(),
      });
    }
  }

  /// Pauses takeaway, or takes orders again. Returns why that failed, or
  /// `null`.
  Future<ApiError?> setPaused({required bool isPaused}) async {
    final before = state;
    if (before is! TakeawayReady || _isChanging) {
      return null;
    }
    _isChanging = true;
    emit(TakeawayReady(before.takeaway, isChanging: true));
    final result = await _repository.pauseTakeaway(isPaused: isPaused);
    _isChanging = false;
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
    }
    if (!isClosed) {
      // Also after an error: only the answer may have got lost.
      await refresh();
    }
    return result.errorOrNull;
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}

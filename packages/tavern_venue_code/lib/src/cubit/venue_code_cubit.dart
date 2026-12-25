import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/venue_code_repository.dart';

/// What is known about the code for guests.
@immutable
sealed class VenueCodeState {
  const VenueCodeState();
}

/// The code is on its way.
final class VenueCodeLoading extends VenueCodeState {
  /// Creates a loading state.
  const VenueCodeLoading();
}

/// The code did not arrive. An old one could be wrong by now, and staff would
/// tell it to guests, so it is not shown.
final class VenueCodeFailure extends VenueCodeState {
  /// Creates a failure caused by [error].
  const VenueCodeFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is VenueCodeFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// Guests need this [code].
final class VenueCodeReady extends VenueCodeState {
  /// Creates a ready state.
  const VenueCodeReady(this.code);

  /// The code now.
  final VenueCode code;

  @override
  bool operator ==(Object other) =>
      other is VenueCodeReady && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

/// Keeps the code for guests up to date, and changes it.
class VenueCodeCubit extends Cubit<VenueCodeState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  VenueCodeCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(const VenueCodeLoading());

  final VenueCodeRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  int _latest = 0;

  /// Fetches the code, and listens for changes until the cubit closes.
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
          if (event.type == venueCodeChangedEvent) {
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

  /// Fetches the code.
  Future<void> refresh() async {
    final request = ++_latest;
    final result = await _repository.fetch();
    _reportRefusal(result);
    // An answer from before the last change would bring the old code back.
    if (!isClosed && request == _latest) {
      emit(switch (result) {
        Ok(:final value) => VenueCodeReady(value.code),
        Err(:final error) => VenueCodeFailure(error),
      });
    }
  }

  /// Tries again after a failure.
  Future<void> retry() {
    emit(const VenueCodeLoading());
    return refresh();
  }

  /// Makes a new code. Returns why that failed, or `null`.
  Future<ApiError?> renew() async {
    final result = await _repository.renew();
    _reportRefusal(result);
    if (!isClosed) {
      // Also after an error: the server may have changed it all the same. And
      // after a change, somebody else may have made another one since.
      await refresh();
    }
    return result.errorOrNull;
  }

  void _reportRefusal(ApiResult<Object?> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
    }
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}

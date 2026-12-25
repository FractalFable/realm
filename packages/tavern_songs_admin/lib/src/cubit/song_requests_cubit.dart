import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/song_request_repository.dart';

/// What is known about the songs that guests want to hear.
@immutable
sealed class SongRequestsState {
  const SongRequestsState();

  /// How many songs wait for staff.
  int get waiting => 0;
}

/// The requests are on their way.
final class SongRequestsLoading extends SongRequestsState {
  /// Creates a loading state.
  const SongRequestsLoading();
}

/// The requests never arrived.
final class SongRequestsFailure extends SongRequestsState {
  /// Creates a failure caused by [error].
  const SongRequestsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is SongRequestsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// Guests have asked for [requests].
final class SongRequestsReady extends SongRequestsState {
  /// Creates a ready state.
  SongRequestsReady(
    List<SongRequestDto> requests, {
    this.isOutdated = false,
    Set<String> sending = const {},
  }) : requests = List.unmodifiable(requests),
       sending = Set.unmodifiable(sending);

  /// Oldest first.
  final List<SongRequestDto> requests;

  /// Whether the server could not be reached since.
  final bool isOutdated;

  /// The ids of those that staff decide about right now.
  final Set<String> sending;

  @override
  int get waiting =>
      requests.where((request) => request.status == .waiting).length;

  @override
  bool operator ==(Object other) =>
      other is SongRequestsReady &&
      listEquals(other.requests, requests) &&
      other.isOutdated == isOutdated &&
      setEquals(other.sending, sending);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(requests),
    isOutdated,
    Object.hashAllUnordered(sending),
  );
}

/// Keeps the requests up to date, and decides about them.
class SongRequestsCubit extends Cubit<SongRequestsState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  SongRequestsCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
  }) : super(const SongRequestsLoading());

  final SongRequestRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  final Set<String> _sending = {};
  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  bool _fetchAgain = false;
  Future<void>? _fetching;

  /// Fetches the requests, and listens for changes until the cubit closes.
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
          // A table can have another name by now, or be gone with its songs.
          if (event.type case songsChangedEvent || tablesChangedEvent) {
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

  /// Fetches the requests. If that fails, the last ones stay. If it is fetching
  /// already, it does so once more after that, because the answer on its way can
  /// be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      _reportRefusal(result);
      if (!isClosed) {
        _take(result);
      }
    }
  }

  /// Shows what arrived, or keeps what was there.
  void _take(ApiResult<SongRequestListDto> result) {
    emit(switch ((result, state)) {
      (Ok(:final value), _) => SongRequestsReady(
        value.requests,
        sending: _sending,
      ),
      (Err(), SongRequestsReady(:final requests)) => SongRequestsReady(
        requests,
        isOutdated: true,
        sending: _sending,
      ),
      (Err(:final error), _) => SongRequestsFailure(error),
    });
  }

  /// Tries again after a failure.
  Future<void> retry() {
    emit(const SongRequestsLoading());
    return refresh();
  }

  /// Says what becomes of the request with this [id]. Returns why that failed,
  /// or `null`. Does nothing while an earlier decision about it is on its way.
  Future<ApiError?> setStatus(String id, SongRequestStatus status) async {
    if (!_sending.add(id)) {
      return null;
    }
    _showSending();
    final result = await _repository.setStatus(id, status);
    if (!_reportRefusal(result) && !isClosed) {
      // Also after an error: the server may have stored it all the same.
      await refresh();
    }
    _sending.remove(id);
    if (!isClosed) {
      _showSending();
    }
    return result.errorOrNull;
  }

  void _showSending() {
    if (state case SongRequestsReady(:final requests, :final isOutdated)) {
      emit(
        SongRequestsReady(requests, isOutdated: isOutdated, sending: _sending),
      );
    }
  }

  /// Returns whether the server no longer accepts this person.
  bool _reportRefusal(ApiResult<Object?> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
      return true;
    }
    return false;
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}

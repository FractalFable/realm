import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/trivia_host_repository.dart';
import 'trivia_questions_cubit.dart' show isRefusal;

/// What the host knows about the quiz.
@immutable
class TriviaHostState {
  /// Creates a state. Without [quiz], it is still loading.
  const TriviaHostState({this.quiz, this.error, this.isBusy = false});

  /// The last answer of the server, or `null` if none has arrived.
  final TriviaStateDto? quiz;

  /// Why the last fetch failed. The [quiz] can then be out of date.
  final ApiError? error;

  /// Whether something that the host did is on its way.
  final bool isBusy;

  /// The quiz that is on, or `null` if there is none, or none any more.
  TriviaGameDto? get game => switch (quiz?.game) {
    final game? when game.phase != .finished => game,
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is TriviaHostState &&
      other.quiz == quiz &&
      other.error == error &&
      other.isBusy == isBusy;

  @override
  int get hashCode => Object.hash(quiz, error, isBusy);
}

/// Hosts the quiz, also together with colleagues on other devices.
class TriviaHostCubit extends Cubit<TriviaHostState> {
  /// Creates a cubit that knows nothing yet; call [listen].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  TriviaHostCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 5),
  }) : super(const TriviaHostState());

  final TriviaHostRepository _repository;

  /// Called after a 401 or 403.
  final void Function() onRefused;

  /// How often it asks while there is no live connection.
  final Duration pollEvery;

  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// Fetches the quiz, and listens for changes until the cubit closes.
  void listen() {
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
          if (event.type == triviaChangedEvent) {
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

  /// Fetches the quiz. If it is fetching already, it does so once more after
  /// that, because the answer on its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch();
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      _reportRefusal(result); // Also after the person has left.
      if (!isClosed) {
        emit(
          TriviaHostState(
            quiz: result.valueOrNull ?? state.quiz,
            error: result.errorOrNull,
            isBusy: state.isBusy,
          ),
        );
      }
    }
    _fetching = null; // Here, so that no call falls between the two.
  }

  /// Opens a quiz with [count] questions, and [seconds] for each.
  Future<ApiError?> start({required int count, required int seconds}) =>
      _do(() => _repository.start(.new(count: count, seconds: seconds)));

  /// Moves [game] on from what the host sees.
  Future<ApiError?> advance(TriviaGameDto game) => _do(
    () => _repository.advance(
      .new(gameId: game.id, phase: game.phase, number: game.number),
    ),
  );

  /// Ends [game] early.
  Future<ApiError?> end(TriviaGameDto game) =>
      _do(() => _repository.end(game.id));

  /// Does one thing at a time, and returns why it failed, or `null`.
  Future<ApiError?> _do(Future<ApiResult<void>> Function() send) async {
    if (state.isBusy || isClosed) {
      return null;
    }
    _setBusy(true);
    final result = await send();
    _reportRefusal(result);
    if (isClosed) {
      return null;
    }
    // Also after an error: a colleague may have been faster, or only the answer
    // got lost.
    await refresh();
    if (isClosed) {
      return null;
    }
    _setBusy(false);
    return result.errorOrNull;
  }

  void _setBusy(bool isBusy) => emit(
    TriviaHostState(quiz: state.quiz, error: state.error, isBusy: isBusy),
  );

  void _reportRefusal(ApiResult<Object?> result) {
    if (isRefusal(result.errorOrNull)) {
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

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/trivia_repository.dart';

/// What keeps a table from playing, or an answer from counting.
enum TriviaProblem {
  /// The server gives no answer. The app keeps asking.
  offline,

  /// The code belongs to no table, so the card is out of date.
  unknownTable,

  /// The answer did not arrive. The guest can choose again.
  notSent,

  /// The answer came too late.
  tooLate,
}

/// What a table knows about the quiz.
@immutable
class TriviaState {
  /// Creates a state. Without [quiz], it is still loading.
  const TriviaState({this.quiz, this.sending, this.problem});

  /// The last answer of the server, or `null` if none has arrived.
  final TriviaStateDto? quiz;

  /// The answer to this question that is on its way, if any.
  final int? sending;

  /// What went wrong, if anything.
  final TriviaProblem? problem;

  /// The quiz that is on, or was until a moment ago.
  TriviaGameDto? get game => quiz?.game;

  @override
  bool operator ==(Object other) =>
      other is TriviaState &&
      other.quiz == quiz &&
      other.sending == sending &&
      other.problem == problem;

  @override
  int get hashCode => Object.hash(quiz, sending, problem);
}

/// Follows the quiz, and plays it for one table.
class TriviaCubit extends Cubit<TriviaState> {
  /// Creates a cubit for the scanned [code], which can be damaged, or for a
  /// screen that everyone sees; call [start].
  TriviaCubit(
    this._repository, {
    required String? code,
    this.idleEvery = const Duration(seconds: 15),
    this.playEvery = const Duration(seconds: 1),
  }) : _code = _parse(code),
       _isDamaged = code != null && _parse(code) == null,
       super(const TriviaState());

  final TriviaRepository _repository;
  final TableCode? _code;
  final bool _isDamaged;

  /// How often it asks whether there is a quiz.
  final Duration idleEvery;

  /// How often it asks while the guest plays, because every second counts.
  final Duration playEvery;

  Timer? _next;

  /// How many pages show the quiz. While one closes, another can open.
  int _players = 0;

  /// Numbers the requests, so that a slow answer never undoes a newer one.
  int _asked = 0;
  int _shown = 0;

  /// The quiz that this table has joined, so that it does so only once.
  String? _joined;
  bool _isJoining = false;

  /// Asks for the quiz now and then until the cubit closes.
  void start() => unawaited(_poll());

  /// Takes the table into the quiz as soon as there is one, and follows it
  /// closely until [leave].
  void play() {
    _players++;
    unawaited(_poll());
  }

  /// Goes on asking only now and then, after each [play] has its [leave]. The
  /// table stays in the quiz.
  void leave() => _players--;

  Future<void> _poll() async {
    _next?.cancel();
    _next = null;
    final number = ++_asked;
    final result = await _repository.fetch(_code);
    if (isClosed) {
      return;
    }
    _take(number, result);
    if (_players > 0) {
      await _join();
    }
    // A newer round of asking may have begun meanwhile.
    if (!isClosed) {
      _next?.cancel();
      _next = Timer(
        _players > 0 ? playEvery : idleEvery,
        () => unawaited(_poll()),
      );
    }
  }

  /// Shows [result] of the request with this [number], unless a newer one has
  /// come already.
  void _take(int number, ApiResult<TriviaStateDto> result) {
    if (number < _shown) {
      return;
    }
    _shown = number;
    switch (result) {
      case Ok(:final value):
        // What happened to an answer matters until the next question, or until
        // it turns out that one has arrived.
        final isOpen =
            _isSameQuestion(value.game) && value.game?.mine?.answer == null;
        emit(
          TriviaState(
            quiz: value,
            sending: isOpen ? state.sending : null,
            problem: switch (state.problem) {
              _ when _isDamaged => .unknownTable,
              .unknownTable => .unknownTable,
              .notSent || .tooLate when isOpen => state.problem,
              _ => null,
            },
          ),
        );
      case Err() when state.problem == null:
        emit(
          TriviaState(
            quiz: state.quiz,
            sending: state.sending,
            problem: .offline,
          ),
        );
      case Err():
        break; // What it says already matters more.
    }
  }

  bool _isSameQuestion(TriviaGameDto? game) =>
      game != null &&
      game.id == state.game?.id &&
      game.number == state.game?.number &&
      game.phase == state.game?.phase;

  Future<void> _join() async {
    final game = state.game;
    final code = _code;
    if (game == null ||
        code == null ||
        _isJoining ||
        game.phase == .finished ||
        game.mine != null ||
        game.id == _joined ||
        state.problem == .unknownTable) {
      return;
    }
    _isJoining = true;
    final number = ++_asked;
    final result = await _repository.join(code);
    _isJoining = false;
    if (isClosed) {
      return;
    }
    if (result.isOk) {
      _joined = game.id;
    }
    if (result.errorOrNull?.code == .notFound) {
      return emit(TriviaState(quiz: state.quiz, problem: .unknownTable));
    }
    _take(number, result);
  }

  /// Answers the question with the one at [index], for the whole table. Its
  /// first answer counts, whoever sends it.
  Future<void> answer(int index) async {
    final game = state.game;
    final code = _code;
    if (game == null ||
        code == null ||
        game.phase != .question ||
        game.mine?.answer != null ||
        state.sending != null) {
      return;
    }
    emit(TriviaState(quiz: state.quiz, sending: index));
    final number = ++_asked;
    final result = await _repository.answer(
      AnswerTriviaRequest(
        tableCode: code,
        gameId: game.id,
        number: game.number,
        answer: index,
      ),
    );
    if (isClosed) {
      return;
    }
    final error = result.errorOrNull?.code;
    if (error == null) {
      // If a newer answer of the server is on the screen already, but does not
      // know this one, it stays on its way until the next.
      _take(number, result);
    } else if (error == .notFound) {
      emit(TriviaState(quiz: state.quiz, problem: .unknownTable));
    } else if (_isSameQuestion(game) && state.game?.mine?.answer == null) {
      // Otherwise only the reply got lost, and the server has the answer.
      emit(
        TriviaState(
          quiz: state.quiz,
          problem: error == .conflict ? .tooLate : .notSent,
        ),
      );
    }
  }

  static TableCode? _parse(String? code) {
    try {
      return code == null ? null : TableCode(value: code);
      // Realm's validation reports a bad value this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    }
  }

  @override
  Future<void> close() {
    _next?.cancel();
    return super.close();
  }
}

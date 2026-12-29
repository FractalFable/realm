import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import 'package:corsair_core/corsair_core.dart';

/// Asks the bot what a player could do in a match, in an isolate of its own, so
/// that the matches do not wait for it. It answers one question after another.
///
/// The bot gets no more than the player at the seat knows: see
/// [MatchCoach.advise].
class CoachDesk(
  final CardCatalog _catalog, {

  /// How long one answer may take, which is usually less than a second.
  final Duration patience = const Duration(seconds: 10),
}) {
  final _waiting = Queue<_Question>();
  _Question? _asked;
  Timer? _silence;
  ReceivePort? _answers;
  SendPort? _questions;
  Isolate? _isolate;
  bool _isClosed = false;

  /// What the player at [seat] could do in [state]: `null` if they have nothing
  /// to choose. Fails if there can be no advice, or if it is not [isWanted] any
  /// more when its turn comes.
  Future<CoachAdvice?> advise(
    GameState state,
    PlayerSeat seat, {
    required bool Function() isWanted,
  }) {
    if (_isClosed) {
      throw StateError('The coach is closed.');
    }
    final question = _Question(
      // The bot does not read it, and it is long.
      state.copyWith(log: const []),
      seat,
      isWanted,
    );
    _waiting.add(question);
    _next();
    return question.answer.future;
  }

  void _next() {
    while (_asked == null && _waiting.isNotEmpty) {
      final question = _waiting.removeFirst();
      if (!question.isWanted()) {
        question.answer.completeError(StateError('Nobody waits for it.'));
        continue;
      }
      _asked = question;
      _silence = Timer(patience, () => _onLost('The coach did not answer.'));
      if (_questions case final port?) {
        port.send((question.state, question.seat));
      } else if (_answers == null) {
        unawaited(_start());
      }
    }
  }

  Future<void> _start() async {
    final answers = _answers = ReceivePort();
    answers.listen((message) => _onMessage(answers, message));
    try {
      final isolate = await Isolate.spawn(
        _run,
        (answers.sendPort, _catalog),
        onExit: answers.sendPort,
        debugName: 'coach',
      );
      if (identical(answers, _answers)) {
        _isolate = isolate;
      } else {
        isolate.kill(priority: Isolate.immediate);
      }
    } on Object catch (error) {
      if (identical(answers, _answers)) _onLost('$error');
    }
  }

  void _onMessage(ReceivePort from, Object? message) {
    if (!identical(from, _answers)) return;
    switch (message) {
      case final SendPort port:
        _questions = port;
        if (_asked case final question?) {
          port.send((question.state, question.seat));
        }
      case (final CoachAdvice? advice, final String? error):
        final question = _asked;
        _asked = null;
        _silence?.cancel();
        if (error != null) {
          question?.answer.completeError(StateError(error));
        } else {
          question?.answer.complete(advice);
        }
        _next();
      // It never ends by itself.
      default:
        _onLost('The coach has stopped.');
    }
  }

  /// The next question starts another one.
  void _onLost(String reason) {
    _stop();
    final question = _asked;
    _asked = null;
    question?.answer.completeError(StateError(reason));
    _next();
  }

  void _stop() {
    _silence?.cancel();
    _answers?.close();
    _isolate?.kill(priority: Isolate.immediate);
    _answers = null;
    _questions = null;
    _isolate = null;
  }

  /// Stops the bot. Questions that are still open fail.
  void close() {
    _isClosed = true;
    _stop();
    final open = [?_asked, ..._waiting];
    _asked = null;
    _waiting.clear();
    for (final question in open) {
      question.answer.completeError(StateError('The coach is closed.'));
    }
  }
}

class _Question(
  final GameState state,
  final PlayerSeat seat,
  final bool Function() isWanted,
) {
  final Completer<CoachAdvice?> answer = Completer();
}

/// The program of the isolate. Says where to ask, and then answers each question
/// with advice or an error.
void _run((SendPort, CardCatalog) start) {
  final (desk, catalog) = start;
  final coach = MatchCoach(catalog);
  final questions = ReceivePort()
    ..listen((question) {
      final (state, seat) = question as (GameState, PlayerSeat);
      try {
        desk.send((coach.advise(state, seat, guessesDeck: true), null));
      } on Object catch (error, trace) {
        desk.send((null, '$error\n$trace'));
      }
    });
  desk.send(questions.sendPort);
}

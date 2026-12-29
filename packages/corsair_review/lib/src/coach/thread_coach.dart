import 'dart:async';
import 'dart:collection';

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// One question to a coach on another thread.
@immutable
class const CoachQuestion({
  required final ReplayRecord record,
  required final PlayerSeat seat,
}) {
  /// Decodes what [toJson] wrote.
  factory CoachQuestion.fromJson(Map<String, Object?> json) => CoachQuestion(
    record: ReplayRecord.fromJson((json['record']! as Map).cast()),
    seat: PlayerSeat.fromName(json['coach']! as String),
  );

  /// Whether [json] is one, and not a job of a review.
  static bool isIn(Map<String, Object?> json) => json.containsKey('coach');

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'coach': seat.name,
    'record': record.toJson(),
  };

  /// What [coach] says, for [ThreadCoach]: the `advice`, or an `error`.
  Map<String, Object?> answeredBy(MatchCoach coach) {
    try {
      return {'advice': ?coach.adviseIn(record, seat)?.toJson()};
    } on Object catch (error, trace) {
      return {'error': '$error\n$trace'};
    }
  }
}

/// A thread that keeps its cards and the match that it was asked about last. It
/// answers one [CoachQuestion] after the other.
typedef CoachThread = ({
  void Function(CoachQuestion question) ask,
  void Function() close,
});

/// Starts a [CoachThread]. It gives the answer to each question to `onAnswer`,
/// or says once with `onLost` that it does not work, or no longer.
typedef OpenCoachThread = CoachThread Function({
  required void Function(Map<String, Object?> answer) onAnswer,
  required void Function(String reason) onLost,
});

/// Asks a coach on another thread, so that the app stays free. If that one is
/// lost, this one does its work.
class ThreadCoach implements Coach {
  /// Creates a [ThreadCoach] for matches with the cards of [catalog]. The thread
  /// starts with the first question.
  ThreadCoach(
    CardCatalog catalog,
    this._openThread, {
    this._patience = const Duration(seconds: 20),
  }) : _catalog = catalog;

  final CardCatalog _catalog;
  final OpenCoachThread _openThread;

  /// How long one answer may take, which is less than a second.
  final Duration _patience;
  final _open = Queue<(CoachQuestion, Completer<CoachAdvice?>)>();
  CoachThread? _thread;
  LocalCoach? _instead;
  Timer? _silence;
  bool _isClosed = false;

  @override
  Future<CoachAdvice?> advise(ReplayRecord record, PlayerSeat seat) {
    if (_isClosed) {
      throw StateError('This coach is closed.');
    }
    if (_instead case final here?) {
      return here.advise(record, seat);
    }
    final question = CoachQuestion(record: record, seat: seat);
    final answer = Completer<CoachAdvice?>();
    _open.add((question, answer));
    try {
      final thread = _thread ??= _openThread(
        onAnswer: _onAnswer,
        onLost: _onLost,
      );
      thread.ask(question);
      // More questions do not make it wait longer for the first answer.
      if (_silence == null) _waitForIt();
    } on Object catch (error) {
      _onLost('$error');
    }
    return answer.future;
  }

  void _waitForIt() {
    _silence?.cancel();
    _silence = _open.isEmpty || _isClosed || _instead != null
        ? null
        : Timer(_patience, () => _onLost('It did not answer.'));
  }

  void _onAnswer(Map<String, Object?> json) {
    if (_isClosed || _instead != null || _open.isEmpty) return;
    final (_, answer) = _open.removeFirst();
    _waitForIt();
    if (json['error'] case final String error) {
      answer.completeError(StateError(error));
    } else {
      answer.complete(switch (json['advice']) {
        final Map<Object?, Object?> advice => CoachAdvice.fromJson(
          advice.cast(),
        ),
        _ => null,
      });
    }
  }

  void _onLost(String _) {
    if (_isClosed || _instead != null) return;
    final here = _instead = LocalCoach(_catalog);
    _silence?.cancel();
    _thread?.close();
    while (_open.isNotEmpty) {
      final (question, answer) = _open.removeFirst();
      answer.complete(here.advise(question.record, question.seat));
    }
  }

  @override
  void close() {
    _isClosed = true;
    _silence?.cancel();
    _thread?.close();
    _instead?.close();
    _open.clear();
  }
}

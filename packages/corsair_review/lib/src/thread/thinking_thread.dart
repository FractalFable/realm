import 'dart:async';
import 'dart:collection';

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// One question to a thread that thinks about matches: for advice to the player
/// at [seat], or with a [kind] for the next move of such a bot there.
@immutable
class const ThreadQuestion({
  required final ReplayRecord record,
  required final PlayerSeat seat,
  final BotKind? kind,
}) {
  /// Decodes what [toJson] wrote.
  factory ThreadQuestion.fromJson(Map<String, Object?> json) => ThreadQuestion(
    record: ReplayRecord.fromJson((json['record']! as Map).cast()),
    seat: PlayerSeat.fromName(json['about']! as String),
    kind: switch (json['bot']) {
      final String name => (
        difficulty: BotDifficulty.fromName(name),
        style: BotStyle.values.byName(json['style']! as String),
      ),
      _ => null,
    },
  );

  /// Whether [json] is one, and not a job of a review.
  static bool isIn(Map<String, Object?> json) => json.containsKey('about');

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'about': seat.name,
    'record': record.toJson(),
    if (kind case (:final difficulty, :final style)) ...{
      'bot': difficulty.name,
      'style': style.name,
    },
  };
}

/// What answers each [ThreadQuestion] on the other thread. It keeps the match
/// that it was asked about last.
class ThreadThinker(final CardCatalog catalog) {
  late final _coach = MatchCoach(catalog);
  late final _bot = MatchBot(catalog);

  /// The `advice` or the `move`, or an `error`.
  Map<String, Object?> answer(ThreadQuestion question) {
    final ThreadQuestion(:record, :seat, :kind) = question;
    try {
      return kind == null
          ? {'advice': ?_coach.adviseIn(record, seat)?.toJson()}
          : {'move': _bot.decideIn(record, seat, kind).toJson()};
    } on Object catch (error, trace) {
      return {'error': '$error\n$trace'};
    }
  }
}

/// A thread that keeps its cards. It answers one [ThreadQuestion] after the
/// other.
typedef ThinkingThread = ({
  void Function(ThreadQuestion question) ask,
  void Function() close,
});

/// Starts a [ThinkingThread]. It gives the answer to each question to
/// `onAnswer`, or says once with `onLost` that it does not work, or no longer.
typedef OpenThinkingThread = ThinkingThread Function({
  required void Function(Map<String, Object?> answer) onAnswer,
  required void Function(String reason) onLost,
});

/// How long one answer may take, which is less than a few seconds.
const Duration _patience = Duration(seconds: 20);

/// Asks another thread, so that the app stays free. If that one is lost, `Here`
/// does its work on this one.
abstract class _Asker<Here, Answer>(
  final OpenThinkingThread _openThread, {
  required final Duration _patience,
}) {
  final _open = Queue<({ThreadQuestion question, Completer<Answer> answer})>();
  ThinkingThread? _thread;
  Here? _instead;
  Timer? _silence;
  bool _isClosed = false;

  Here _openHere();
  void _closeHere(Here here);
  Future<Answer> _askHere(Here here, ThreadQuestion question);
  Answer _read(Map<String, Object?> json);

  /// Starts the thread, if it has not started yet.
  void _start() {
    if (_thread != null || _instead != null) return;
    try {
      _thread = _openThread(onAnswer: _onAnswer, onLost: _onLost);
    } on Object catch (error) {
      _onLost('$error');
    }
  }

  Future<Answer> _ask(ThreadQuestion question) {
    if (_isClosed) {
      throw StateError('Nobody thinks here any more.');
    }
    _start();
    if (_instead case final here?) {
      return _askHere(here, question);
    }
    final answer = Completer<Answer>();
    _open.add((question: question, answer: answer));
    try {
      _thread!.ask(question);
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
    final (question: _, :answer) = _open.removeFirst();
    _waitForIt();
    if (json['error'] case final String error) {
      answer.completeError(StateError(error));
    } else {
      answer.complete(_read(json));
    }
  }

  void _onLost(String _) {
    if (_isClosed || _instead != null) return;
    final here = _instead = _openHere();
    _silence?.cancel();
    _thread?.close();
    while (_open.isNotEmpty) {
      final (:question, :answer) = _open.removeFirst();
      answer.complete(_askHere(here, question));
    }
  }

  /// Stops all.
  void close() {
    _isClosed = true;
    _silence?.cancel();
    _thread?.close();
    if (_instead case final here?) _closeHere(here);
    _open.clear();
  }
}

/// A coach on another thread, which starts with the first question.
class ThreadCoach extends _Asker<LocalCoach, CoachAdvice?> implements Coach {
  /// Creates a [ThreadCoach] for matches with the cards of the catalog.
  ThreadCoach(this._catalog, super._openThread, {super.patience = _patience});

  final CardCatalog _catalog;

  @override
  LocalCoach _openHere() => LocalCoach(_catalog);

  @override
  void _closeHere(LocalCoach here) => here.close();

  @override
  Future<CoachAdvice?> _askHere(LocalCoach here, ThreadQuestion question) =>
      here.advise(question.record, question.seat);

  @override
  CoachAdvice? _read(Map<String, Object?> json) => switch (json['advice']) {
    final Map<Object?, Object?> advice => CoachAdvice.fromJson(advice.cast()),
    _ => null,
  };

  @override
  Future<CoachAdvice?> advise(ReplayRecord record, PlayerSeat seat) =>
      _ask(ThreadQuestion(record: record, seat: seat));
}

/// A bot on another thread. That starts at once, because the first move comes
/// soon, and reading the cards takes about as long as thinking about it.
class ThreadBot extends _Asker<LocalBotThinker, BotMove> implements BotThinker {
  /// Creates a [ThreadBot] for matches with the cards of the catalog.
  ThreadBot(this._catalog, super._openThread, {super.patience = _patience}) {
    _start();
  }

  final CardCatalog _catalog;

  @override
  LocalBotThinker _openHere() => LocalBotThinker(_catalog);

  @override
  void _closeHere(LocalBotThinker here) => here.close();

  @override
  Future<BotMove> _askHere(LocalBotThinker here, ThreadQuestion question) =>
      here.decide(question.record, question.seat, question.kind!);

  @override
  BotMove _read(Map<String, Object?> json) =>
      BotMove.fromJson((json['move']! as Map).cast());

  @override
  Future<BotMove> decide(ReplayRecord record, PlayerSeat seat, BotKind kind) =>
      _ask(ThreadQuestion(record: record, seat: seat, kind: kind));
}

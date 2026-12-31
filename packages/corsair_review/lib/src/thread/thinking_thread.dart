import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_web_worker/background.dart';

import 'review_thread.dart';
import 'think.dart';

/// Opens a coach that thinks on another thread. See [OpenCoach].
Coach openCoach(CardCatalog catalog) =>
    ThreadCoach(catalog, () => _openThread(catalog));

/// Opens a bot that thinks on another thread. See [OpenBotThinker].
BotThinker openBotThinker(CardCatalog catalog) =>
    ThreadBot(catalog, () => _openThread(catalog));

/// One answer takes less than a few seconds.
BackgroundThread _openThread(CardCatalog catalog) =>
    openReviewThread(catalog.jsonPieces, patience: const Duration(seconds: 20));

/// Asks another thread, so that the app stays free. If that one is lost, `Here`
/// does its work on this one.
abstract class _Asker<Here, Reply>(
  final BackgroundThread Function() _openThread,
) {
  BackgroundThread? _thread;
  Here? _here;
  bool _isClosed = false;

  Here _openHere();
  void _closeHere(Here here);
  Future<Reply> _askHere(Here here, ThreadQuestion question);
  Reply _read(Map<String, Object?> json);

  /// Starts the thread, if it has not started yet.
  BackgroundThread _start() => _thread ??= _openThread();

  Future<Reply> _ask(ThreadQuestion question) async {
    if (_isClosed) {
      throw StateError('Nobody thinks here any more.');
    }
    try {
      return _read(await _start().ask(question).single);
    } on BackgroundLost {
      // Nobody waits for it any more.
      if (_isClosed) return await Completer<Reply>().future;
      return await _askHere(_here ??= _openHere(), question);
    }
  }

  /// Stops all.
  void close() {
    _isClosed = true;
    _thread?.close();
    if (_here case final here?) _closeHere(here);
  }
}

/// A coach on another thread, which starts with the first question.
class ThreadCoach extends _Asker<LocalCoach, CoachAdvice?> implements Coach {
  /// Creates a [ThreadCoach] for matches with the cards of the catalog.
  ThreadCoach(this._catalog, super._openThread);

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
  ThreadBot(this._catalog, super._openThread) {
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

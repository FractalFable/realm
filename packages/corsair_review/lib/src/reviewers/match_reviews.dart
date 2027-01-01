import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_web_worker/background.dart';

import '../thread/review_thread.dart';
import 'open_review.dart';
import 'review_job.dart';

/// Reviews one match after the other on the same threads. Most of the time of a
/// single review goes into giving each thread the cards, and here that is done
/// once.
class MatchReviews {
  /// Creates one for matches with the cards of the catalog. It starts its
  /// threads with the first match, or the given number of them.
  MatchReviews(
    this._catalog, {
    int? threads,
    this._openThread = openReviewThread,
  }) : _count = threads ?? reviewThreads(processorCount);

  final CardCatalog _catalog;
  final int _count;
  final BackgroundThread Function(Iterable<String> cards) _openThread;
  List<BackgroundThread>? _threads;

  /// Those that will not answer any more.
  final Set<BackgroundThread> _lost = {};

  /// How many lost threads get another one. A device that cannot start any
  /// must not try forever.
  int _spares = 3;
  final Set<StreamSubscription<ReviewNews>> _running = {};
  bool _isClosed = false;

  /// What the player at [seat] did in [record], in the order of the match, or
  /// only the decisions at [steps]. Fails if the match cannot be reviewed, and
  /// never completes if this is closed before.
  Future<List<ReviewedMove>> review(
    ReplayRecord record,
    PlayerSeat seat, {
    List<int>? steps,
  }) {
    final answer = Completer<List<ReviewedMove>>();
    if (_isClosed) return answer.future;
    final threads = _readyThreads();
    // A decision of a lost thread can come twice.
    final moves = <int, ReviewedMove>{};
    late final StreamSubscription<ReviewNews> running;
    // Cancelled by [close], or when it is done.
    // ignore: cancel_subscriptions
    running =
        shareReview(
          _catalog,
          record,
          seat,
          threads: _count,
          steps: steps,
          openThread: (job) {
            final thread = threads[job.part];
            return thread
                .ask(job)
                .handleError((Object error, StackTrace trace) {
                  _lost.add(thread);
                  Error.throwWithStackTrace(error, trace);
                }, test: (error) => error is BackgroundLost)
                .map(ReviewNews.fromJson);
          },
        ).listen(
          (news) {
            if (news.move case final move?) moves[move.step] = move;
          },
          onError: (Object error, StackTrace trace) {
            _running.remove(running);
            answer.completeError(error, trace);
          },
          onDone: () {
            _running.remove(running);
            answer.complete([
              for (final step in moves.keys.toList()..sort()) moves[step]!,
            ]);
          },
          cancelOnError: true,
        );
    _running.add(running);
    return answer.future;
  }

  /// The threads for the next match, with new ones for those that are lost.
  List<BackgroundThread> _readyThreads() {
    BackgroundThread open() => _openThread(_catalog.jsonPieces);
    final threads = [
      for (final thread
          in _threads ?? [for (var i = 0; i < _count; i++) open()])
        if (_spares > 0 && _lost.remove(thread))
          _replace(thread, open)
        else
          thread,
    ];
    return _threads = threads;
  }

  BackgroundThread _replace(
    BackgroundThread lost,
    BackgroundThread Function() open,
  ) {
    _spares--;
    lost.close();
    return open();
  }

  /// Stops all work.
  void close() {
    _isClosed = true;
    for (final running in _running) {
      unawaited(running.cancel());
    }
    _running.clear();
    _threads?.forEach((thread) => thread.close());
  }
}

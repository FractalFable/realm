import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// Starts to review what the player at a seat did in a match. Ends once
/// everything is reviewed, and stops the work when nobody listens any more.
typedef OpenReview = Stream<ReviewNews> Function(
  CardCatalog catalog,
  ReplayRecord record,
  PlayerSeat seat,
);

/// What a review has found out so far.
@immutable
class const ReviewNews({
  /// How many decisions there are in all.
  required final int total,

  /// The decision that was reviewed now, or `null` at the start.
  final ReviewedMove? move,
}) {
  /// Decodes what [toJson] wrote.
  factory ReviewNews.fromJson(Map<String, Object?> json) => ReviewNews(
    total: json['total']! as int,
    move: switch (json['move']) {
      final Map<Object?, Object?> move => ReviewedMove.fromJson(move.cast()),
      _ => null,
    },
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {'total': total, 'move': ?move?.toJson()};
}

/// A share of the decisions of a match, for one thread.
@immutable
class const ReviewJob({
  required final ReplayRecord record,
  required final PlayerSeat seat,

  /// Which share this is, from 0 to [parts] - 1.
  final int part = 0,
  final int parts = 1,
}) {
  /// Decodes what [toJson] wrote.
  factory ReviewJob.fromJson(Map<String, Object?> json) => ReviewJob(
    record: ReplayRecord.fromJson((json['record']! as Map).cast()),
    seat: PlayerSeat.fromName(json['seat']! as String),
    part: json['part']! as int,
    parts: json['parts']! as int,
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'record': record.toJson(),
    'seat': seat.name,
    'part': part,
    'parts': parts,
  };

  /// Reviews one decision after the other, those of the first turns first.
  Iterable<ReviewNews> run(CardCatalog catalog) sync* {
    final reviewer = MatchReviewer(catalog, record, seat);
    final decisions = reviewer.decisions;
    yield ReviewNews(total: decisions.length);
    for (var i = part; i < decisions.length; i += parts) {
      yield ReviewNews(
        total: decisions.length,
        move: reviewer.review(decisions[i]),
      );
    }
  }
}

/// How many threads share a match on a device with [cores]. Each keeps a copy
/// of all cards, and with more of them most of the time goes into that.
int reviewThreads(int cores) => math.min(math.max(cores - 1, 1), 4);

/// A thread for a review did not start, or broke. The work can be done on
/// another one.
class const ReviewThreadLost(final String reason) implements Exception {
  @override
  String toString() => 'ReviewThreadLost: $reason';
}

/// Shares a review between [threads] of [openThread]. What a lost one leaves is
/// done on this thread, with a pause after each decision so that the app can
/// draw. Decisions can then come twice.
Stream<ReviewNews> shareReview(
  CardCatalog catalog,
  ReplayRecord record,
  PlayerSeat seat, {
  required int threads,
  required Stream<ReviewNews> Function(ReviewJob job) openThread,
}) {
  final running = <StreamSubscription<ReviewNews>>{};
  final news = StreamController<ReviewNews>();
  var isCancelled = false;

  void start(Stream<ReviewNews> work, {ReviewJob? orHere}) {
    late final StreamSubscription<ReviewNews> thread;
    void end() {
      running.remove(thread);
      if (running.isEmpty && !news.isClosed) {
        unawaited(news.close());
      }
    }

    // Cancelled below, or when it is done.
    // ignore: cancel_subscriptions
    thread = work.listen(
      news.add,
      onError: (Object error, StackTrace trace) {
        if (isCancelled) {
          return;
        }
        if (error is ReviewThreadLost && orHere != null) {
          start(_here(catalog, orHere));
        } else {
          news.addError(error, trace);
        }
        end();
      },
      onDone: end,
      cancelOnError: true,
    );
    running.add(thread);
  }

  news
    ..onListen = () {
      for (var part = 0; part < threads; part++) {
        final job = ReviewJob(
          record: record,
          seat: seat,
          part: part,
          parts: threads,
        );
        start(openThread(job), orHere: job);
      }
    }
    ..onCancel = () async {
      isCancelled = true;
      await Future.wait([for (final thread in running) thread.cancel()]);
    };
  return news.stream;
}

Stream<ReviewNews> _here(CardCatalog catalog, ReviewJob job) async* {
  // Only a timer lets a browser draw.
  await Future<void>.delayed(Duration.zero);
  for (final news in job.run(catalog)) {
    yield news;
    await Future<void>.delayed(Duration.zero);
  }
}

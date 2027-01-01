import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_web_worker/background.dart';

import '../thread/review_thread.dart';
import 'review_job.dart';

/// Reviews a match on other threads, so that the app stays free. See
/// [OpenReview].
Stream<ReviewNews> openReview(
  CardCatalog catalog,
  ReplayRecord record,
  PlayerSeat seat,
) {
  // One text for all of them.
  final cards = [jsonEncode(catalog)];
  return shareReview(
    catalog,
    record,
    seat,
    threads: reviewThreads(processorCount),
    openThread: (job) =>
        openReviewThread(cards).ask(job, isLast: true).map(ReviewNews.fromJson),
  );
}

/// How many threads share a match on a device with [cores]. Each keeps a copy
/// of all cards, and with more of them most of the time goes into that.
int reviewThreads(int cores) => math.min(math.max(cores - 1, 1), 4);

/// Shares a review between [threads] of [openThread]. What a lost one leaves is
/// done on this thread, with a pause after each decision so that the app can
/// draw. Decisions can then come twice.
Stream<ReviewNews> shareReview(
  CardCatalog catalog,
  ReplayRecord record,
  PlayerSeat seat, {
  required int threads,
  required Stream<ReviewNews> Function(ReviewJob job) openThread,
  List<int>? steps,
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
        if (error is BackgroundLost && orHere != null) {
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
          steps: steps,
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

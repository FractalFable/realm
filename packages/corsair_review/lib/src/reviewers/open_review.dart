import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:corsair_core/corsair_core.dart';

import 'review_job.dart';

/// Reviews a match in isolates, so that the app stays free. See [OpenReview].
Stream<ReviewNews> openReview(
  CardCatalog catalog,
  ReplayRecord record,
  PlayerSeat seat,
) {
  final cards = catalog.toJson();
  return shareReview(
    catalog,
    record,
    seat,
    threads: reviewThreads(Platform.numberOfProcessors),
    openThread: (job) => _isolate(cards, job),
  );
}

Stream<ReviewNews> _isolate(Map<String, Object?> cards, ReviewJob job) {
  final messages = ReceivePort();
  final news = StreamController<ReviewNews>();
  Isolate? isolate;

  void end([Object? error]) {
    messages.close();
    isolate?.kill(priority: Isolate.immediate);
    if (!news.isClosed) {
      if (error != null) {
        news.addError(error);
      }
      unawaited(news.close());
    }
  }

  Future<void> start() async {
    messages.listen((message) {
      switch (message) {
        case final Map<String, Object?> json:
          news.add(ReviewNews.fromJson(json));
        case true:
          end();
        case final String error:
          end(StateError(error));
        // It says nothing when it ends without being done.
        default:
          end(const ReviewThreadLost('Its isolate ended.'));
      }
    });
    try {
      final spawned = await Isolate.spawn(
        _run,
        (messages.sendPort, cards, job.toJson()),
        onExit: messages.sendPort,
        debugName: 'review',
      );
      isolate = spawned;
      if (news.isClosed) {
        spawned.kill(priority: Isolate.immediate);
      }
    } on Object catch (error) {
      end(ReviewThreadLost('$error'));
    }
  }

  news
    ..onListen = () {
      unawaited(start());
    }
    ..onCancel = end;
  return news.stream;
}

/// The program of the isolate. Answers with each [ReviewNews], and with `true`
/// once it is done, or with a text if it failed.
void _run((SendPort, Map<String, Object?>, Map<String, Object?>) start) {
  final (app, cards, job) = start;
  try {
    final catalog = CardCatalog.fromJson(cards);
    for (final news in ReviewJob.fromJson(job).run(catalog)) {
      app.send(news.toJson());
    }
    app.send(true);
  } on Object catch (error, trace) {
    app.send('$error\n$trace');
  }
}

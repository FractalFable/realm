import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

import 'review_job.dart';

/// Where `review_worker.dart` is.
final String workerScript = ui_web.assetManager.getAssetUrl(
  'packages/corsair_review/assets/review_worker.js',
);

/// Reviews a match in web workers, so that the page stays free. See
/// [OpenReview].
Stream<ReviewNews> openReview(
  CardCatalog catalog,
  ReplayRecord record,
  PlayerSeat seat,
) {
  final cards = jsonEncode(catalog).toJS;
  return shareReview(
    catalog,
    record,
    seat,
    threads: reviewThreads(window.navigator.hardwareConcurrency),
    openThread: (job) => _worker(cards, job),
  );
}

/// Runs `review_worker.dart`.
Stream<ReviewNews> _worker(JSString cards, ReviewJob job) {
  final news = StreamController<ReviewNews>();
  Worker? worker;
  // One that says nothing at all would keep the review from ending.
  Timer? silence;

  void end([Object? error]) {
    silence?.cancel();
    worker?.terminate();
    if (!news.isClosed) {
      if (error != null) {
        news.addError(error);
      }
      unawaited(news.close());
    }
  }

  void lose(String reason) {
    if (!news.isClosed) {
      // The review still goes on, so this is the only sign.
      console.error('A review worker was lost: $reason'.toJS);
      end(ReviewThreadLost(reason));
    }
  }

  // A decision takes less than a second.
  void waitForIt() {
    silence?.cancel();
    silence = Timer(
      const Duration(seconds: 30),
      () => lose('It did not answer.'),
    );
  }

  news
    ..onListen = () {
      try {
        waitForIt();
        worker = Worker(workerScript.toJS)
          ..onmessage = ((MessageEvent event) {
            if (news.isClosed) {
              return;
            }
            waitForIt();
            final json = (jsonDecode((event.data! as JSString).toDart) as Map)
                .cast<String, Object?>();
            if (json['error'] case final String error) {
              end(StateError(error));
            } else if (json['done'] == true) {
              end();
            } else {
              news.add(ReviewNews.fromJson(json));
            }
          }).toJS
          ..onerror = ((Event _) => lose('The browser could not run it.')).toJS
          ..postMessage(cards)
          ..postMessage(''.toJS)
          ..postMessage(jsonEncode(job).toJS);
      } on Object catch (error) {
        lose('$error');
      }
    }
    ..onCancel = end;
  return news.stream;
}

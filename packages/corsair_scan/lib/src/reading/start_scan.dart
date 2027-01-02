import 'package:corsair_vision/corsair_vision.dart';
import 'package:realm_web_worker/background.dart';

import 'scan_job.dart';

/// A [ScanJob] that somebody works on. Whoever does not need it any more stops
/// it, and then `cards` fails.
typedef RunningScan = ({Future<List<ReadCard>> cards, void Function() stop});

/// Starts a [ScanJob] beside the app, so that the app can draw meanwhile.
typedef StartScan = RunningScan Function(ScanJob job);

/// Like [RunningScan], but for a page of Cardmarket. It is `null` if the picture
/// shows none.
typedef RunningMarketScan = ({Future<MarketPage?> page, void Function() stop});

/// Like [StartScan], but for a page of Cardmarket.
typedef StartMarketScan = RunningMarketScan Function(ScanJob job);

/// Reads a picture on a thread of its own. See [StartScan].
RunningScan startScan(ScanJob job) {
  final (:answers, :stop) = _start(job);
  return (cards: answers.map(ReadCard.fromJson).toList(), stop: stop);
}

/// Reads a picture on a thread of its own. See [StartMarketScan].
RunningMarketScan startMarketScan(ScanJob job) {
  final (:answers, :stop) = _start(job);
  return (
    page: answers
        .map(MarketPage.fromJson)
        .toList()
        .then((pages) => pages.firstOrNull),
    stop: stop,
  );
}

({Stream<Map<String, Object?>> answers, void Function() stop}) _start(
  ScanJob job,
) {
  final thread = openBackground(
    readPicture,
    script: 'packages/corsair_scan/assets/scan_worker.js',
    start: job.toPieces(),
  );
  return (
    answers: thread.ask(const <String, Object?>{}, isLast: true),
    stop: thread.close,
  );
}

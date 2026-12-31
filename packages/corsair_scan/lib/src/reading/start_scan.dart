import 'package:corsair_vision/corsair_vision.dart';
import 'package:realm_web_worker/background.dart';

import 'scan_job.dart';

/// A [ScanJob] that somebody works on. Whoever does not need it any more stops
/// it, and then `cards` fails.
typedef RunningScan = ({Future<List<ReadCard>> cards, void Function() stop});

/// Starts a [ScanJob] beside the app, so that the app can draw meanwhile.
typedef StartScan = RunningScan Function(ScanJob job);

/// Reads a picture on a thread of its own. See [StartScan].
RunningScan startScan(ScanJob job) {
  final thread = openBackground(
    readPicture,
    script: 'packages/corsair_scan/assets/scan_worker.js',
    start: job.toPieces(),
  );
  return (
    cards: thread
        .ask(const <String, Object?>{}, isLast: true)
        .map(ReadCard.fromJson)
        .toList(),
    stop: thread.close,
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:corsair_vision/corsair_vision.dart';
import 'package:web/web.dart';

import 'scan_job.dart';

/// Where `scan_worker.dart` is.
final String _script = ui_web.assetManager.getAssetUrl(
  'packages/corsair_scan/assets/scan_worker.js',
);

/// Reads a picture in a web worker. See [StartScan].
RunningScan startScan(ScanJob job) {
  final cards = Completer<List<ReadCard>>();
  final worker = Worker(_script.toJS);
  void stop() => worker.terminate();
  void fail(String reason) {
    stop();
    if (!cards.isCompleted) cards.completeError(StateError(reason));
  }

  worker
    ..onmessage = ((MessageEvent event) {
      switch (jsonDecode((event.data! as JSString).toDart)) {
        case final List<Object?> read:
          stop();
          cards.complete([
            for (final card in read)
              ReadCard.fromJson((card! as Map).cast<String, Object?>()),
          ]);
        case final other:
          fail('$other');
      }
    }).toJS
    ..onerror = ((Event _) => fail('The browser could not run it.')).toJS
    ..postMessage(
      <JSAny?>[
        job.width.toJS,
        job.height.toJS,
        job.rgba.toJS,
        job.cards.toJS,
        job.deckSize?.toJS,
        job.prints?.toJS,
      ].toJS,
    );
  return (cards: cards.future, stop: stop);
}

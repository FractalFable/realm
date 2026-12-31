import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart';

import 'scan_job.dart';

/// The program of a web worker that reads one picture. It gets the parts of a
/// [ScanJob] in a list, and answers with a list of cards as JSON, or with a text
/// that says what went wrong.
void main() {
  final page = globalContext as DedicatedWorkerGlobalScope;
  page.onmessage = ((MessageEvent event) {
    Object answer;
    try {
      final [width, height, rgba, cards, deckSize, prints] =
          (event.data! as JSArray<JSAny?>).toDart;
      answer = ScanJob(
        width: (width! as JSNumber).toDartInt,
        height: (height! as JSNumber).toDartInt,
        rgba: (rgba! as JSUint8Array).toDart,
        cards: (cards! as JSString).toDart,
        deckSize: (deckSize as JSNumber?)?.toDartInt,
        prints: (prints as JSUint8Array?)?.toDart,
      ).run();
    } on Object catch (error, trace) {
      answer = '$error\n$trace';
    }
    page.postMessage(jsonEncode(answer).toJS);
  }).toJS;
}

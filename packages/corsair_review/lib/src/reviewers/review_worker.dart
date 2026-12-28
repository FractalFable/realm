import 'dart:convert';
import 'dart:js_interop';

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

import 'review_job.dart';

/// The program of a web worker: reviews a share of one match.
///
/// All messages are JSON. The first one is the [CardCatalog] and the second one
/// the [ReviewJob]. The answers are each [ReviewNews], and `{'done': true}` at
/// the end, or `{'error': <text>}`.
void main() {
  final page = globalContext as DedicatedWorkerGlobalScope;
  void answer(Object json) => page.postMessage(jsonEncode(json).toJS);
  CardCatalog? catalog;
  page.onmessage = ((MessageEvent event) {
    try {
      final json = (jsonDecode((event.data! as JSString).toDart) as Map)
          .cast<String, Object?>();
      if (catalog case final catalog?) {
        ReviewJob.fromJson(json).run(catalog).forEach(answer);
        answer(const {'done': true});
      } else {
        catalog = CardCatalog.fromJson(json);
      }
    } on Object catch (error, trace) {
      answer({'error': '$error\n$trace'});
    }
  }).toJS;
}

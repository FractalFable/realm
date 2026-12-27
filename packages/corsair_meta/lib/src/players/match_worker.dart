import 'dart:convert';
import 'dart:js_interop';

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

/// The program of a web worker: plays the matches that the page sends.
///
/// All messages are JSON. The first one is the [CardCatalog], which the worker
/// answers with `{}` as soon as it is ready. Each one after that is a
/// [MatchPair], and the answer is its [MatchupRecord], or `{'error': <text>}`.
void main() {
  final page = globalContext as DedicatedWorkerGlobalScope;
  CardCatalog? catalog;
  page.onmessage = ((MessageEvent event) {
    final json = (jsonDecode((event.data! as JSString).toDart) as Map)
        .cast<String, Object?>();
    Map<String, Object?> answer;
    try {
      if (catalog case final catalog?) {
        answer = MatchPair.fromJson(json).play(catalog).toJson();
      } else {
        catalog = CardCatalog.fromJson(json);
        answer = const {};
      }
    } on Object catch (error, stackTrace) {
      answer = {'error': '$error\n$stackTrace'};
    }
    page.postMessage(jsonEncode(answer).toJS);
  }).toJS;
}

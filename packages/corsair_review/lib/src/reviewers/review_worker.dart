import 'dart:convert';
import 'dart:js_interop';

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

import '../thread/thinking_thread.dart';
import 'review_job.dart';

/// The program of a web worker: reviews a share of one match, or thinks for a
/// coach or a bot in one that goes on.
///
/// All messages are JSON. The first ones are the pieces of
/// [CardCatalog.jsonPieces], or all of it in one, and then an empty text. A
/// [ReviewJob] after it is answered with each [ReviewNews], and `{'done': true}`
/// at the end. Each [ThreadQuestion] has one answer. `{'error': <text>}` says
/// what went wrong, with `'broken': true` if it was the catalog, without which
/// there are no answers at all.
void main() {
  final page = globalContext as DedicatedWorkerGlobalScope;
  void answer(Object json) => page.postMessage(jsonEncode(json).toJS);
  final pieces = StringBuffer();
  ThreadThinker? thinker;
  Map<String, Object?> decoded(String text) =>
      (jsonDecode(text) as Map).cast<String, Object?>();
  page.onmessage = ((MessageEvent event) {
    try {
      final text = (event.data! as JSString).toDart;
      if (thinker case final thinker?) {
        final json = decoded(text);
        if (ThreadQuestion.isIn(json)) {
          answer(thinker.answer(ThreadQuestion.fromJson(json)));
          return;
        }
        ReviewJob.fromJson(json).run(thinker.catalog).forEach(answer);
        answer(const {'done': true});
      } else if (text.isEmpty) {
        final cards = decoded(pieces.toString());
        pieces.clear();
        thinker = ThreadThinker(CardCatalog.fromJson(cards));
      } else {
        pieces.write(text);
      }
    } on Object catch (error, trace) {
      answer({'error': '$error\n$trace', if (thinker == null) 'broken': true});
    }
  }).toJS;
}

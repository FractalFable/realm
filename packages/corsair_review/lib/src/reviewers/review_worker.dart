import 'dart:convert';
import 'dart:js_interop';

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

import '../coach/thread_coach.dart';
import 'review_job.dart';

/// The program of a web worker: reviews a share of one match, or gives advice in
/// one that goes on.
///
/// All messages are JSON. The first one is the [CardCatalog]. A [ReviewJob] after
/// it is answered with each [ReviewNews], and `{'done': true}` at the end. Each
/// [CoachQuestion] has one answer. `{'error': <text>}` says what
/// went wrong, with `'broken': true` if it was the catalog, without which there
/// are no answers at all.
void main() {
  final page = globalContext as DedicatedWorkerGlobalScope;
  void answer(Object json) => page.postMessage(jsonEncode(json).toJS);
  CardCatalog? catalog;
  MatchCoach? coach;
  page.onmessage = ((MessageEvent event) {
    try {
      final json = (jsonDecode((event.data! as JSString).toDart) as Map)
          .cast<String, Object?>();
      if (catalog case final catalog?) {
        if (CoachQuestion.isIn(json)) {
          answer(
            CoachQuestion.fromJson(json)
                .answeredBy(coach ??= MatchCoach(catalog)),
          );
          return;
        }
        ReviewJob.fromJson(json).run(catalog).forEach(answer);
        answer(const {'done': true});
      } else {
        catalog = CardCatalog.fromJson(json);
      }
    } on Object catch (error, trace) {
      answer({'error': '$error\n$trace', if (catalog == null) 'broken': true});
    }
  }).toJS;
}

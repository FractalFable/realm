import 'dart:convert';
import 'dart:js_interop';

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

import '../reviewers/open_review_web.dart' show workerScript;
import 'thread_coach.dart';

/// Opens a coach in a web worker. See [OpenCoach].
Coach openCoach(CardCatalog catalog) => ThreadCoach(
  catalog,
  ({required onAnswer, required onLost}) =>
      _worker(jsonEncode(catalog).toJS, onAnswer: onAnswer, onLost: onLost),
);

/// Runs `review_worker.dart`.
CoachThread _worker(
  JSString cards, {
  required void Function(Map<String, Object?> answer) onAnswer,
  required void Function(String reason) onLost,
}) {
  void lose(String reason) {
    // The coach still answers, so this is the only sign.
    console.error('The worker of the coach was lost: $reason'.toJS);
    onLost(reason);
  }

  final worker = Worker(workerScript.toJS)
    ..onmessage = ((MessageEvent event) {
      final json = (jsonDecode((event.data! as JSString).toDart) as Map)
          .cast<String, Object?>();
      if (json['broken'] == true) {
        lose('${json['error']}');
      } else {
        onAnswer(json);
      }
    }).toJS
    ..onerror = ((Event _) => lose('The browser could not run it.')).toJS
    ..postMessage(cards);
  return (
    ask: (question) => worker.postMessage(jsonEncode(question).toJS),
    // JavaScript has no tear-offs.
    // ignore: unnecessary_lambdas
    close: () => worker.terminate(),
  );
}

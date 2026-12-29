import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:corsair_core/corsair_core.dart';
import 'package:web/web.dart';

import '../reviewers/open_review_web.dart' show workerScript;
import 'thinking_thread.dart';

/// Opens a coach in a web worker. See [OpenCoach].
Coach openCoach(CardCatalog catalog) =>
    ThreadCoach(catalog, _workerFor(catalog));

/// Opens a bot in a web worker. See [OpenBotThinker].
BotThinker openBotThinker(CardCatalog catalog) =>
    ThreadBot(catalog, _workerFor(catalog));

OpenThinkingThread _workerFor(CardCatalog catalog) =>
    ({required onAnswer, required onLost}) =>
        _worker(catalog.jsonPieces, onAnswer: onAnswer, onLost: onLost);

/// Runs `review_worker.dart`.
ThinkingThread _worker(
  Iterable<String> cards, {
  required void Function(Map<String, Object?> answer) onAnswer,
  required void Function(String reason) onLost,
}) {
  void lose(String reason) {
    // The app still thinks itself, so this is the only sign.
    console.error('A thinking worker was lost: $reason'.toJS);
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
    ..onerror = ((Event _) => lose('The browser could not run it.')).toJS;

  final pieces = cards.iterator;
  List<ThreadQuestion>? waiting = [];
  Timer? next;
  void send() {
    try {
      final time = Stopwatch()..start();
      while (pieces.moveNext()) {
        worker.postMessage(pieces.current.toJS);
        // All at once would stop the page for up to a second on a phone. A
        // hidden page draws nothing, but gets its timers only once a second.
        if (!document.hidden && time.elapsedMilliseconds >= 8) {
          next = Timer(Duration.zero, send);
          return;
        }
      }
      worker.postMessage(''.toJS);
      for (final question in waiting!) {
        worker.postMessage(jsonEncode(question).toJS);
      }
      waiting = null;
    } on Object catch (error) {
      lose('$error');
    }
  }

  next = Timer(Duration.zero, send);
  return (
    ask: (question) => switch (waiting) {
      final waiting? => waiting.add(question),
      null => worker.postMessage(jsonEncode(question).toJS),
    },
    close: () {
      next?.cancel();
      worker.terminate();
    },
  );
}

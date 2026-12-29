import 'dart:async';
import 'dart:isolate';

import 'package:corsair_core/corsair_core.dart';

import 'thread_coach.dart';

/// Opens a coach in an isolate. See [OpenCoach].
Coach openCoach(CardCatalog catalog) => ThreadCoach(
  catalog,
  ({required onAnswer, required onLost}) =>
      _isolate(catalog.toJson(), onAnswer: onAnswer, onLost: onLost),
);

CoachThread _isolate(
  Map<String, Object?> cards, {
  required void Function(Map<String, Object?> answer) onAnswer,
  required void Function(String reason) onLost,
}) {
  final messages = ReceivePort();
  final waiting = <CoachQuestion>[];
  SendPort? questions;
  Isolate? isolate;
  var isClosed = false;

  void close() {
    isClosed = true;
    messages.close();
    isolate?.kill(priority: Isolate.immediate);
  }

  messages.listen((message) {
    switch (message) {
      case final SendPort port:
        questions = port;
        for (final question in waiting) {
          port.send(question.toJson());
        }
        waiting.clear();
      case final Map<String, Object?> answer:
        onAnswer(answer);
      // It never ends by itself.
      default:
        onLost(message is String ? message : 'Its isolate ended.');
    }
  });
  Future<void> start() async {
    try {
      final spawned = await Isolate.spawn(
        _run,
        (messages.sendPort, cards),
        onExit: messages.sendPort,
        debugName: 'coach',
      );
      isolate = spawned;
      if (isClosed) {
        spawned.kill(priority: Isolate.immediate);
      }
    } on Object catch (error) {
      onLost('$error');
    }
  }

  unawaited(start());
  return (
    ask: (question) => switch (questions) {
      final port? => port.send(question.toJson()),
      null => waiting.add(question),
    },
    close: close,
  );
}

/// The program of the isolate. Says where to ask, and then answers each
/// question. A text says why it cannot.
void _run((SendPort, Map<String, Object?>) start) {
  final (app, cards) = start;
  try {
    final coach = MatchCoach(CardCatalog.fromJson(cards));
    final questions = ReceivePort()
      ..listen(
        (question) => app.send(
          CoachQuestion.fromJson(question as Map<String, Object?>)
              .answeredBy(coach),
        ),
      );
    app.send(questions.sendPort);
  } on Object catch (error, trace) {
    app.send('$error\n$trace');
  }
}

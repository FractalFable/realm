import 'dart:async';
import 'dart:isolate';

import 'package:corsair_vision/corsair_vision.dart';

import 'scan_job.dart';

/// Reads a picture in an isolate. See [StartScan].
RunningScan startScan(ScanJob job) {
  final messages = ReceivePort();
  final cards = Completer<List<ReadCard>>();
  Isolate? isolate;
  var isStopped = false;

  void stop() {
    isStopped = true;
    messages.close();
    isolate?.kill(priority: Isolate.immediate);
  }

  messages.listen((message) {
    switch (message) {
      case final List<ReadCard> read:
        cards.complete(read);
      case final String error:
        cards.completeError(StateError(error));
      default:
        cards.completeError(StateError('Its isolate ended.'));
    }
    stop();
  });
  Future<void> start() async {
    try {
      final spawned = await Isolate.spawn(
        _run,
        (messages.sendPort, job),
        onExit: messages.sendPort,
        debugName: 'scan',
      );
      isolate = spawned;
      if (isStopped) spawned.kill(priority: Isolate.immediate);
    } on Object catch (error) {
      if (!cards.isCompleted) cards.completeError(StateError('$error'));
      stop();
    }
  }

  unawaited(start());
  return (cards: cards.future, stop: stop);
}

void _run((SendPort, ScanJob) start) {
  final (app, job) = start;
  try {
    app.send(job.run());
  } on Object catch (error, trace) {
    app.send('$error\n$trace');
  }
}

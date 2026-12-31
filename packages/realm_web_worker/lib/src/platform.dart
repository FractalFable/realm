import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'background_thread.dart';

/// How many threads this device can run at the same time.
int get processorCount => Platform.numberOfProcessors;

/// Whether a timer goes off soon.
bool mayPause() => true;

/// Nobody reads what an installed app says.
void warn(String text) {}

/// Runs [program] in an isolate.
OpenWire wireTo(BackgroundProgram program, {required String script}) =>
    ({required onText, required onLost}) {
      final messages = ReceivePort();
      final waiting = <String>[];
      SendPort? other;
      Isolate? isolate;
      var isClosed = false;

      messages.listen((message) {
        switch (message) {
          case final String text:
            onText(text);
          case final SendPort port:
            other = port;
            waiting
              ..forEach(port.send)
              ..clear();
          // It says nothing when it ends, which it never does by itself.
          default:
            onLost('Its isolate ended.');
        }
      });
      Future<void> start() async {
        try {
          final spawned = await Isolate.spawn(
            _run,
            (messages.sendPort, program),
            onExit: messages.sendPort,
            debugName: script,
          );
          isolate = spawned;
          if (isClosed) spawned.kill(priority: Isolate.immediate);
        } on Object catch (error) {
          onLost('$error');
        }
      }

      unawaited(start());
      return (
        send: (text) => switch (other) {
          final port? => port.send(text),
          null => waiting.add(text),
        },
        close: () {
          isClosed = true;
          messages.close();
          isolate?.kill(priority: Isolate.immediate);
        },
      );
    };

void _run((SendPort, BackgroundProgram) start) {
  final (app, program) = start;
  final host = ProgramHost(program, app.send);
  final messages = ReceivePort()
    ..listen((text) => host.receive(text as String));
  app.send(messages.sendPort);
}

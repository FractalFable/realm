import 'dart:js_interop';

import 'package:web/web.dart';

import 'background_thread.dart';

/// Runs [program] for the page that opened this worker with `openBackground`.
void runAsWorker(BackgroundProgram program) {
  final page = globalContext as DedicatedWorkerGlobalScope;
  final host = ProgramHost(program, (text) => page.postMessage(text.toJS));
  page.onmessage = ((MessageEvent event) {
    host.receive((event.data! as JSString).toDart);
  }).toJS;
}

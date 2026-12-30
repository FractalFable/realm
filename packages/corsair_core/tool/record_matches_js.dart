import 'dart:js_interop';

import 'recording.dart';

/// `record_matches.dart` as JavaScript, for the engine in a browser: there
/// Dart works out some numbers of the bot with the browser's own functions,
/// so only matches recorded this way can be compared with the WebAssembly
/// build to the last digit. `rust/corsair_engine/web/record.mjs` runs it.
void main() => record(
  [for (final arg in _host.args.toDart) arg.toDart],
  read: (path) => _host.read(path),
  write: (text) => _host.write(text),
  say: (text) => _host.say(text),
);

@JS('corsairRecorder')
external _Host get _host;

extension type _Host._(JSObject _) implements JSObject {
  external JSArray<JSString> get args;
  external String read(String path);
  external void write(String text);
  external void say(String text);
}

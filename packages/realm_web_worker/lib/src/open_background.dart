import 'background_thread.dart';
import 'platform.dart' if (dart.library.js_interop) 'platform_web.dart';

/// Starts [program] with the pieces of [start], on a thread of its own.
///
/// An isolate runs [program] itself, so it has to be a function at the top of a
/// file. A web worker runs the asset [script], such as
/// `packages/<package>/assets/<name>.js`, whose `main` calls `runAsWorker` with
/// the same [program].
BackgroundThread openBackground(
  BackgroundProgram program, {
  required String script,
  required Iterable<String> start,
  Duration? patience,
  Duration? startWithin,
}) => BackgroundThread(
  wireTo(program, script: script),
  start: start,
  patience: patience,
  startWithin: startWithin,
  // The app usually does the work itself then, so this is the only sign.
  onLost: (reason) => warn('$script was lost: $reason'),
  mayPause: mayPause,
);

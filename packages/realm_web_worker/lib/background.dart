/// Runs a Dart program beside the app, so that the app can draw meanwhile: in an
/// isolate, or in a web worker, because a browser has no isolates.
library;

export 'src/background_thread.dart'
    show
        Answer,
        BackgroundLost,
        BackgroundProgram,
        BackgroundThread,
        OpenWire,
        Wire;
export 'src/open_background.dart';
export 'src/platform.dart'
    if (dart.library.js_interop) 'src/platform_web.dart'
    show processorCount;

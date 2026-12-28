/// Turns notifications on and off in the browser that a Tavern app runs in.
library;

export 'src/no_push_device.dart'
    if (dart.library.js_interop) 'src/browser_push_device.dart';
export 'src/push_device.dart';

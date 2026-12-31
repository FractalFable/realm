import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart';

import 'background_thread.dart';

/// How many threads this device can run at the same time.
int get processorCount => window.navigator.hardwareConcurrency;

/// Whether a timer goes off soon. A hidden page draws nothing, but gets its
/// timers only once a second.
bool mayPause() => !document.hidden;

/// Says something to who looks for a problem.
void warn(String text) => console.error(text.toJS);

/// Runs [script], which has the program in it.
OpenWire wireTo(BackgroundProgram _, {required String script}) =>
    ({required onText, required onLost}) {
      final worker = Worker(ui_web.assetManager.getAssetUrl(script).toJS)
        ..onmessage = ((MessageEvent event) {
          onText((event.data! as JSString).toDart);
        }).toJS
        ..onerror = ((Event _) => onLost('The browser could not run it.')).toJS;
      return (
        send: (text) => worker.postMessage(text.toJS),
        // The compiler for the web allows nothing shorter.
        // ignore: unnecessary_lambdas
        close: () => worker.terminate(),
      );
    };

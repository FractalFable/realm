import 'dart:js_interop';

import 'package:web/web.dart';

/// Lets the browser ask before the page closes or reloads, whenever [isNeeded]
/// says so at that moment. Call what this returns to stop it.
///
/// The browser chooses the words, and those on iPhones and iPads don't ask.
void Function() askBeforePageExit(bool Function() isNeeded) {
  final listener = ((Event event) {
    if (isNeeded()) {
      event.preventDefault();
    }
  }).toJS;
  window.addEventListener('beforeunload', listener);
  return () => window.removeEventListener('beforeunload', listener);
}

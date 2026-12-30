import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:corsair_table/corsair_table.dart' show WholeScreen;
import 'package:flutter/foundation.dart';
import 'package:web/web.dart';

/// The screen that the browser can fill with the app, or `null` if this is no
/// browser, or one that cannot, such as on an iPhone.
WholeScreen? openBrowserScreen() => switch (document.documentElement) {
  final page? when page.has('requestFullscreen') => _BrowserScreen(page),
  _ => null,
};

class _BrowserScreen extends ChangeNotifier implements WholeScreen {
  _BrowserScreen(this._page) {
    document.addEventListener(
      'fullscreenchange',
      ((Event _) => notifyListeners()).toJS,
    );
  }

  final Element _page;
  bool _isWanted = false;

  @override
  bool get isFilled => document.fullscreenElement != null;

  @override
  Future<void> fill({required bool isFilled}) async {
    _isWanted = isFilled;
    try {
      if (isFilled) await _page.requestFullscreen().toDart;
      // Somebody can have changed their mind while the browser was at it.
      if (!_isWanted && this.isFilled) await document.exitFullscreen().toDart;
    } on Object {
      // The browser says no, such as inside another page. The table then only
      // fills the page.
    }
  }
}

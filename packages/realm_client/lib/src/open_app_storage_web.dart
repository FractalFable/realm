import 'package:web/web.dart';

import 'app_storage.dart';

/// The storage of [app] in this browser.
AppStorage openAppStorage(String app) => _BrowserStorage('$app.');

/// A private window, or a full storage, can refuse. That is no reason for an app
/// to stop.
final class const _BrowserStorage(final String _prefix) implements AppStorage {
  @override
  String? read(String name) =>
      _try(() => window.localStorage.getItem('$_prefix$name'));

  @override
  bool write(String name, String text) =>
      _try(() {
        window.localStorage.setItem('$_prefix$name', text);
        return true;
      }) ??
      false;

  @override
  void remove(String name) =>
      _try(() => window.localStorage.removeItem('$_prefix$name'));

  static T? _try<T>(T? Function() run) {
    try {
      return run();
      // The browser throws its own objects, which are no Exception.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }
}

import 'package:web/web.dart';

import 'outbox.dart';

/// Where this device keeps unsent changes: the storage of the browser.
DeviceStorage openDeviceStorage() => _BrowserStorage();

/// A private window, or a full storage, refuses to keep anything. That must not
/// stop the save itself: then a change lasts only as long as the page.
final class _BrowserStorage implements DeviceStorage {
  @override
  List<String> names(String prefix) =>
      _try(() {
        final storage = window.localStorage;
        return [
          for (var i = 0; i < storage.length; i++)
            if (storage.key(i) case final name? when name.startsWith(prefix))
              name,
        ];
      }) ??
      const [];

  @override
  String? read(String name) =>
      _try<String?>(() => window.localStorage.getItem(name));

  @override
  bool write(String name, String text) =>
      _try(() {
        window.localStorage.setItem(name, text);
        return true;
      }) ??
      false;

  @override
  void remove(String name) => _try(() => window.localStorage.removeItem(name));

  static T? _try<T>(T Function() run) {
    try {
      return run();
      // The browser throws its own objects, which are no Exception.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }
}

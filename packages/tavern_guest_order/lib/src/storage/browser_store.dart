import 'package:web/web.dart';

import 'order_token_store.dart';

/// Named after the app, because the staff app shares the same storage.
const _key = 'tavern_guest.order_tokens';

/// Keeps the tokens in this browser, or until the app closes if the browser
/// does not allow that, as some do in private windows.
OrderTokenStore openOrderTokenStore() {
  try {
    final storage = window.localStorage;
    storage.setItem(_key, storage.getItem(_key) ?? '[]');
    return OrderTokenStore(
      read: () => storage.getItem(_key),
      write: (text) => storage.setItem(_key, text),
    );
    // The browser can throw whatever it wants here.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return .inMemory();
  }
}

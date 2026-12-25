import 'package:web/web.dart';

import 'order_token_store.dart';
import 'saved_text.dart';

/// Named after the app, because the staff app shares the same storage.
const _key = 'tavern_guest.order_tokens';

/// Keeps the tokens in this browser, or until the app closes if the browser
/// does not allow that, as some do in private windows or when they are full.
OrderTokenStore openOrderTokenStore() {
  String? unsaved;
  return OrderTokenStore(
    read: () => unsaved ?? _try(() => window.localStorage.getItem(_key)),
    write: (text) {
      unsaved = text;
      _try(() {
        window.localStorage.setItem(_key, text);
        unsaved = null;
      });
    },
  );
}

/// Keeps the text called [name] in this tab, or until the page closes if the
/// browser does not allow that.
SavedText openSavedText(String name) {
  final key = 'tavern_guest.$name';
  String? unsaved;
  return SavedText(
    read: () => unsaved ?? _try(() => window.sessionStorage.getItem(key)),
    write: (text) {
      unsaved = text;
      _try(() {
        window.sessionStorage.setItem(key, text);
        unsaved = null;
      });
    },
  );
}

T? _try<T>(T? Function() run) {
  try {
    return run();
    // The browser can throw whatever it wants here.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return null;
  }
}

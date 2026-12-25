import 'package:web/web.dart';

import 'order_token_store.dart';
import 'saved_text.dart';

/// Keeps the tokens in this browser, or until the app closes if the browser
/// does not allow that, as some do in private windows or when they are full.
OrderTokenStore openOrderTokenStore() {
  final saved = openKeptText('order_tokens');
  return OrderTokenStore(read: saved.read, write: saved.write);
}

/// Keeps the text called [name] in this browser, or until the app closes if the
/// browser does not allow that.
SavedText openKeptText(String name) => _open(name, () => window.localStorage);

/// Keeps the text called [name] in this tab, or until the page closes if the
/// browser does not allow that.
SavedText openSavedText(String name) =>
    _open(name, () => window.sessionStorage);

/// The names start with the app, because the staff app shares the same storage.
SavedText _open(String name, Storage Function() storage) {
  final key = 'tavern_guest.$name';
  String? unsaved;
  return SavedText(
    read: () => unsaved ?? _try(() => storage().getItem(key)),
    write: (text) {
      unsaved = text;
      _try(() {
        storage().setItem(key, text);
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

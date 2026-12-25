import 'order_token_store.dart';
import 'saved_text.dart';

/// Keeps the tokens in this browser. Elsewhere, until the app closes.
OrderTokenStore openOrderTokenStore() => .inMemory();

/// Keeps the text called [name] in this browser. Elsewhere, until the app
/// closes.
SavedText openKeptText(String name) => .inMemory();

/// Keeps the text called [name] until the app closes.
SavedText openSavedText(String name) => .inMemory();

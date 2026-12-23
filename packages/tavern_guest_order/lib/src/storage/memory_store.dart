import 'order_token_store.dart';

/// Keeps the tokens in this browser. Elsewhere, until the app closes.
OrderTokenStore openOrderTokenStore() => .inMemory();

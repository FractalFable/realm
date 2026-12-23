import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Remembers the tokens of a guest's orders, also after the page reloads.
class OrderTokenStore {
  /// Creates a store that keeps one text through [read] and [write].
  const OrderTokenStore({required this.read, required this.write});

  /// Keeps the tokens until the app closes. For tests and previews.
  factory OrderTokenStore.inMemory() {
    String? kept;
    return OrderTokenStore(read: () => kept, write: (text) => kept = text);
  }

  /// The text that was written last, or `null`.
  final String? Function() read;

  /// Keeps a text.
  final void Function(String text) write;

  /// The tokens, oldest first. Anything unreadable counts as none.
  List<OrderToken> load() {
    try {
      return switch (jsonDecode(read() ?? '[]')) {
        final List<Object?> tokens => tokens.map(OrderToken.fromJson).toList(),
        _ => const [],
      };
    } on FormatException {
      return const [];
      // Realm's fromJson factories report bad data this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return const [];
    }
  }

  /// Adds [token]. Only the newest ones stay, as many as one request can have.
  void add(OrderToken token) {
    final tokens = [...load().where((old) => old != token), token];
    final tooMany = tokens.length - MyOrdersRequest.maxTokens;
    _save(tooMany > 0 ? tokens.sublist(tooMany) : tokens);
  }

  /// Forgets [token].
  void remove(OrderToken token) =>
      _save(load().where((old) => old != token).toList());

  void _save(List<OrderToken> tokens) =>
      write(jsonEncode([for (final token in tokens) token.toJson()]));
}

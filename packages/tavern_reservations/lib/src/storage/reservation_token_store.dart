import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Remembers the tokens of a guest's reservations. It keeps nothing about the
/// guest, because others may use the same browser.
class ReservationTokenStore {
  /// Creates a store that keeps one text through [read] and [write].
  ReservationTokenStore({required this.read, required this.write});

  /// Keeps the tokens until the app closes. For tests and previews.
  factory ReservationTokenStore.inMemory([String? text]) {
    var kept = text;
    return ReservationTokenStore(
      read: () => kept,
      write: (text) => kept = text,
    );
  }

  /// The text that was written last, or `null`.
  final String? Function() read;

  /// Keeps a text.
  final void Function(String text) write;

  /// The wishes that are on their way, or that may have arrived although no
  /// answer came back. Sending one again with its token does not make a second
  /// one. They last until the app closes, also if the guest leaves the page.
  final Map<OrderToken, RequestReservationRequest> unsure = {};

  /// Whether the server has said that it knows [token].
  bool hasArrived(OrderToken token) =>
      !unsure.containsKey(token) && load().contains(token);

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

  /// Adds [token].
  void add(OrderToken token) =>
      _save([...load().where((old) => old != token), token]);

  /// Forgets [tokens].
  void removeAll(Set<OrderToken> tokens) =>
      _save(load().where((old) => !tokens.contains(old)).toList());

  void _save(List<OrderToken> tokens) =>
      write(jsonEncode([for (final token in tokens) token.toJson()]));
}

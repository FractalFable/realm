import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/foundation.dart';

import 'ui/solo_setup_dialog.dart';

/// A deck that the bot can get by chance, with an ID that stays when the deck
/// changes.
@immutable
class const SoloDeck({
  required final String id,
  required final DeckList deck,

  /// Whether the player has built or changed it.
  required final bool isOwn,
});

/// The same decks as [soloOpponentDecks], with their IDs: those of [saved], then
/// the starter decks of [catalog].
///
/// Turn [onlyLegal] off for those that cannot be played at the moment, too.
List<SoloDeck> soloDecks({
  required CardCatalog catalog,
  List<SavedDeckDto> saved = const [],
  bool onlyLegal = true,
}) {
  final starters = catalog.readyDecks;
  return [
    for (final deck in [
      for (final own in saved)
        if (own.toDeckList() case final deck
            when !starters.values.any((starter) => isSameDeck(deck, starter)))
          SoloDeck(id: own.id, deck: deck, isOwn: true),
      // A changed starter deck is saved under the ID of that starter deck.
      for (final MapEntry(:key, :value) in starters.entries)
        SoloDeck(id: 'unchanged-$key', deck: value, isOwn: false),
    ])
      if (!onlyLegal || validateDeck(deck.deck, catalog).isEmpty) deck,
  ];
}

/// What the bot plays when nobody has chosen its deck: any of [decks] whose ID
/// is not in [off], but not the same as [against] if there is another. If all
/// are off, it is any of [decks]. `null` if there is none.
DeckList? randomSoloOpponent({
  required List<SoloDeck> decks,
  required DeckList against,
  Set<String> off = const {},
  Random? random,
}) {
  final on = [
    for (final deck in decks)
      if (!off.contains(deck.id)) deck,
  ];
  final possible = on.isEmpty ? decks : on;
  final others = [
    for (final deck in possible)
      if (!isSameDeck(deck.deck, against)) deck,
  ];
  final choices = others.isEmpty ? possible : others;
  return choices.isEmpty
      ? null
      : choices[(random ?? Random()).nextInt(choices.length)].deck;
}

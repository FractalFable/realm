import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:meta/meta.dart';

/// A card that was read from a picture, and what the player made of it.
@immutable
class const ScannedCard({
  required final String cardId,
  required final int copies,

  /// Where it is in the picture, or `null` if the player added it.
  required final Area? area,

  /// Other cards that it may be, the most likely one first.
  final List<String> others = const [],

  /// Whether it may be another card, and the player has not said yet.
  final bool isCardUnclear = false,

  /// Whether the picture does not say how many copies there are.
  final bool areCopiesUnclear = false,
}) {
  /// Whether the player should have a look.
  bool get isUnclear => isCardUnclear || areCopiesUnclear;

  /// The same place in the picture with another card.
  ScannedCard as(String id) => ScannedCard(
    cardId: id,
    copies: copies,
    area: area,
    others: [
      if (id != cardId) cardId,
      for (final other in others)
        if (other != id) other,
    ],
    areCopiesUnclear: areCopiesUnclear,
  );

  /// The same card with another number of [copies], which the player knows.
  ScannedCard times(int copies) => ScannedCard(
    cardId: cardId,
    copies: copies,
    area: area,
    others: others,
    isCardUnclear: isCardUnclear,
  );
}

/// The deck in a picture, while the player checks it.
@immutable
class ScannedDeck {
  /// Creates a deck of [cards] with this [leader].
  ScannedDeck({required this.leader, required List<ScannedCard> cards})
    : cards = List.unmodifiable(cards);

  /// Puts [read] together to a deck: finds its Leader, and prefers cards that
  /// may be in a deck with that one.
  factory ScannedDeck.from(List<ReadCard> read, CardCatalog catalog) {
    CardDefinition? known(ReadCard card) => catalog[card.cardId];
    final leaders = [
      for (final card in read)
        if (known(card)?.type == .leader) card,
    ];
    final leader =
        leaders.where((card) => card.isCardSure).firstOrNull ??
        leaders.firstOrNull;
    final leaderCard = leader == null ? null : known(leader);
    bool isAllowed(String id) => switch (catalog[id]) {
      null => false,
      final card =>
        card.type != .leader &&
            (leaderCard == null || catalog.allowsInDeck(card, leaderCard)),
    };

    final used = <String>{
      for (final card in read)
        if (card.isCardSure) card.cardId,
    };
    ScannedCard scanned(ReadCard card) {
      final options = [card.cardId, ...card.others];
      final fitting = card.isCardSure
          ? null
          : options
                .where((id) => isAllowed(id) && !used.contains(id))
                .firstOrNull;
      final id = fitting ?? card.cardId;
      used.add(id);
      return ScannedCard(
        cardId: id,
        copies: math.max(1, card.copies),
        area: card.area,
        others: [
          for (final other in options)
            if (other != id && isAllowed(other)) other,
        ],
        isCardUnclear: !card.isCardSure || !isAllowed(id),
        areCopiesUnclear: !card.areCopiesSure,
      );
    }

    final cards = [
      for (final card in read)
        if (!leaders.contains(card) && known(card) != null) scanned(card),
    ];
    return ScannedDeck(
      leader: leader == null
          ? null
          : ScannedCard(
              cardId: leader.cardId,
              copies: 1,
              area: leader.area,
              others: [
                for (final other in leader.others)
                  if (catalog[other]?.type == .leader) other,
              ],
              isCardUnclear: !leader.isCardSure || leaders.length > 1,
            ),
      cards: [
        ...cards.where((card) => card.isUnclear),
        ...cards.where((card) => !card.isUnclear),
      ],
    );
  }

  /// `null` if there is none in the picture.
  final ScannedCard? leader;

  /// The other cards. Those that were unclear at first come first, and stay
  /// there, so that none moves away while the player changes it.
  final List<ScannedCard> cards;

  /// How many cards the deck has beside its Leader.
  int get size => cards.fold(0, (sum, card) => sum + card.copies);

  /// How many of the cards that are there the player should look at.
  int get unclear =>
      cards.where((card) => card.isUnclear).length +
      (leader?.isUnclear ?? false ? 1 : 0);

  /// This deck with another [leader].
  ScannedDeck withLeader(ScannedCard leader) =>
      ScannedDeck(leader: leader, cards: cards);

  /// This deck with [card] at [index], or without the one there.
  ScannedDeck withCard(int index, ScannedCard? card) => ScannedDeck(
    leader: leader,
    cards: [...cards.take(index), ?card, ...cards.skip(index + 1)],
  );

  /// This deck with one more [card].
  ScannedDeck plus(ScannedCard card) =>
      ScannedDeck(leader: leader, cards: [...cards, card]);

  /// The deck for the deck builder, or `null` without a Leader.
  DeckList? toDeckList(CardCatalog catalog) {
    final leader = this.leader;
    if (leader == null) return null;
    final copies = <String, int>{};
    for (final card in cards) {
      copies[card.cardId] = (copies[card.cardId] ?? 0) + card.copies;
    }
    return DeckList(
      name: catalog[leader.cardId]?.nameWithId ?? leader.cardId,
      leaderId: leader.cardId,
      mainDeck: [
        for (final MapEntry(:key, :value) in copies.entries)
          if (value > 0) DeckEntry(cardId: key, count: value),
      ],
    );
  }
}

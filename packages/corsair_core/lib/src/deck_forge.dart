import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'deck.dart';
import 'rng.dart';

/// Makes decks and picks cards for modes in which a player starts small and
/// opponents have to come from somewhere, with whatever cards there are.
///
/// The same arguments always give the same result.
@immutable
class DeckForge {
  /// Creates a [DeckForge] that uses only the cards of [pool], or every card of
  /// [catalog] that the engine can play as printed.
  DeckForge(this.catalog, {Iterable<CardDefinition>? pool})
    : pool = List.unmodifiable([
        for (final card in pool ?? catalog.manifest.cards)
          if (card.type != .leader && !card.isUnscripted) card,
      ]);

  /// Where Leaders are looked up.
  final CardCatalog catalog;

  /// The cards to choose from, without Leaders.
  final List<CardDefinition> pool;

  /// The cards of [pool] that a deck with [leader] may have.
  List<CardDefinition> cardsFor(CardDefinition leader) => [
    for (final card in pool)
      if (card.colors.every(leader.colors.contains)) card,
  ];

  /// A deck of [size] cards for [leaderId], with up to [copies] of each.
  ///
  /// [strength] goes from 0, the plainest cards, to 1, the best ones that fit
  /// the Leader. How good a card is, is only a guess from what it says. If there
  /// are too few different cards, the deck gets more copies.
  DeckList build({
    required String name,
    required String leaderId,
    required int seed,
    int size = mainDeckRequiredSize,
    int copies = 4,
    double strength = 0.5,
  }) {
    final leader = catalog.require(leaderId);
    final cards = cardsFor(leader);
    if (cards.isEmpty) {
      throw ArgumentError.value(leaderId, 'leaderId', 'No cards fit it.');
    }
    final ranked = _ranked(cards, leader, strength, SeededRng(seed));
    final kinds = (size / copies).ceil();
    final chosen = <CardDefinition>[];
    for (final slot in _Slot.values) {
      chosen.addAll(
        ranked.where(slot.holds).take((kinds * slot.share).round()),
      );
    }
    // Whatever a slot had too few cards for goes to the others.
    for (final card in ranked) {
      if (chosen.length >= kinds) {
        break;
      }
      if (!chosen.contains(card)) {
        chosen.add(card);
      }
    }
    final counts = <String, int>{};
    var left = size;
    while (left > 0) {
      for (final card in chosen) {
        final count = left < copies ? left : copies;
        if (count > 0) {
          counts[card.id] = (counts[card.id] ?? 0) + count;
          left -= count;
        }
      }
    }
    return DeckList(
      name: name,
      leaderId: leader.id,
      mainDeck: [
        for (final MapEntry(:key, :value) in counts.entries)
          DeckEntry(cardId: key, count: value),
      ],
    );
  }

  /// [count] different cards to offer to somebody who plays [leaderId], without
  /// those in [except]. Cards that share a trait with the Leader come up more
  /// often, and cards without any effect less often.
  List<CardDefinition> offers({
    required String leaderId,
    required int seed,
    int count = 3,
    Set<String> except = const {},
  }) {
    final leader = catalog.require(leaderId);
    final left = [
      for (final card in cardsFor(leader))
        if (!except.contains(card.id)) card,
    ];
    final offers = <CardDefinition>[];
    var rng = SeededRng(seed);
    while (offers.length < count && left.isNotEmpty) {
      final weights = [for (final card in left) _offerWeight(card, leader)];
      final total = weights.fold(0, (sum, weight) => sum + weight);
      final (roll, next) = rng.nextInt(total);
      rng = next;
      var index = 0;
      var passed = weights.first;
      while (passed <= roll) {
        passed += weights[++index];
      }
      offers.add(left.removeAt(index));
    }
    return offers;
  }

  static int _offerWeight(CardDefinition card, CardDefinition leader) =>
      (card.abilities.isEmpty && card.keywords.isEmpty ? 1 : 3) *
      (_sharesTrait(card, leader) ? 3 : 1);

  static bool _sharesTrait(CardDefinition card, CardDefinition leader) =>
      card.traits.any(leader.traits.contains);

  /// [cards] with the ones that suit [strength] first, in a random order among
  /// about equal ones.
  static List<CardDefinition> _ranked(
    List<CardDefinition> cards,
    CardDefinition leader,
    double strength,
    SeededRng rng,
  ) {
    final byWorth = [...cards]
      ..sort((a, b) {
        final difference = worth(a, leader).compareTo(worth(b, leader));
        return difference != 0 ? difference : a.id.compareTo(b.id);
      });
    var next = rng;
    final keys = <String, double>{};
    for (final (index, card) in byWorth.indexed) {
      final rank = byWorth.length == 1 ? 1.0 : index / (byWorth.length - 1);
      final (roll, after) = next.nextInt(1000);
      next = after;
      keys[card.id] = (rank - strength).abs() + roll / 2500;
    }
    return byWorth..sort((a, b) {
      final difference = keys[a.id]!.compareTo(keys[b.id]!);
      return difference != 0 ? difference : a.id.compareTo(b.id);
    });
  }

  /// A guess at how good [card] is with [leader].
  @visibleForTesting
  static double worth(CardDefinition card, CardDefinition leader) =>
      (card.power ?? 0) / 1000 -
      (card.cost ?? 0) +
      card.counter / 2000 +
      card.keywords.length +
      card.abilities.length +
      (_sharesTrait(card, leader) ? 0.5 : 0);
}

/// What a deck needs some of, so that there is something to play each turn.
enum _Slot(final double share) {
  cheap(0.38),
  middle(0.26),
  big(0.2),
  other(0.16);

  bool holds(CardDefinition card) {
    final cost = card.cost ?? 0;
    return switch (this) {
      cheap => card.type == .character && cost <= 2,
      middle => card.type == .character && cost >= 3 && cost <= 4,
      big => card.type == .character && cost >= 5,
      other => card.type != .character,
    };
  }
}

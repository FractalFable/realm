import 'dart:math';

import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'card_fit.dart';
import 'deck.dart';
import 'rng.dart';

/// Makes decks and picks cards for modes in which a player starts small and
/// opponents have to come from somewhere, with whatever cards there are.
///
/// The same arguments always give the same result.
@immutable
class DeckForge {
  /// Creates a [DeckForge] that uses those of [cards], or of all the cards of
  /// [catalog], that decks may have and the engine can play as printed. Of a
  /// card with several printings it uses the first.
  DeckForge(this.catalog, {Iterable<CardDefinition>? cards})
    : pool = List.unmodifiable(
        {
          for (final card
              in (cards ?? catalog.manifest.cards).toList().reversed)
            if (card.type != .leader &&
                !card.isUnscripted &&
                catalog.maxCopiesFor(card.baseCardId) > 0)
              card.baseCardId: card,
        }.values.toList().reversed,
      );

  /// Has the rules for decks and the lists of banned and limited cards.
  final CardCatalog catalog;

  /// The cards to choose from, without Leaders.
  final List<CardDefinition> pool;

  /// The Leaders for whom the bot can play a deck in [format], one printing of
  /// each.
  List<CardDefinition> leadersFor(GameFormat? format) => {
    for (final card in catalog.manifest.cards.reversed)
      if (card.type == .leader &&
          !card.isUnscripted &&
          validateDeck(
            DeckList(name: card.name, leaderId: card.id, mainDeck: const []),
            catalog,
            format: format,
          ).every((issue) => issue.code == .wrongMainDeckSize))
        card.baseCardId: card,
  }.values.toList().reversed.toList();

  /// The cards of [pool] that a deck with [leader] may have.
  List<CardDefinition> cardsFor(CardDefinition leader) => [
    for (final card in pool)
      if (catalog.allowsInDeck(card, leader)) card,
  ];

  /// A deck of [size] cards for [leader], with up to [copies] of each. Without
  /// them, the rules decide.
  ///
  /// [strength] goes from 0, the plainest cards, to 1, the best ones that fit
  /// the Leader. How good a card is, is only a guess from what it says. If there
  /// are too few different cards, the deck gets more copies.
  DeckList build({
    required String name,
    required CardDefinition leader,
    required int seed,
    int? size,
    int? copies,
    double strength = 0.5,
  }) {
    final cards = cardsFor(leader);
    if (cards.isEmpty) {
      throw ArgumentError.value(leader.id, 'leader', 'No cards fit it.');
    }
    final ranked = _ranked(cards, leader, strength, SeededRng(seed));
    final total = size ?? catalog.rules.minDeckSize;
    final most = copies ?? catalog.rules.copies;
    int copiesOf(CardDefinition card) =>
        min(most, catalog.maxCopiesFor(card.baseCardId));
    final kinds = (total / most).ceil();
    final chosen = <CardDefinition>[];
    for (final slot in _Slot.values) {
      chosen.addAll(
        ranked.where(slot.holds).take((kinds * slot.share).round()),
      );
    }
    // Whatever a slot had too few cards for goes to the others.
    var room = chosen.fold(0, (sum, card) => sum + copiesOf(card));
    for (final card in ranked) {
      if (room >= total) {
        break;
      }
      if (!chosen.contains(card)) {
        chosen.add(card);
        room += copiesOf(card);
      }
    }
    final counts = <String, int>{};
    var left = total;
    while (left > 0) {
      for (final card in chosen) {
        final count = min(left, copiesOf(card));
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

  /// [start] with the cards that it still needs to be a whole deck: those that
  /// go best with the ones it has and with its Leader, and that give it
  /// something to play on each turn. Nothing leaves it.
  ///
  /// Cards named in [avoid] by their base IDs don't come in, and with [owned],
  /// only as many copies of each as it says. Throws [ArgumentError] if too few
  /// cards are left, see [roomFor].
  DeckList complete(
    DeckList start, {
    GameFormat? format,
    Set<String> avoid = const {},
    Map<String, int>? owned,
  }) {
    final leader = catalog.require(start.leaderId);
    final counts = <String, int>{};
    final held = <_Slot, int>{};
    for (final DeckEntry(:cardId, :count) in start.mainDeck) {
      final card = catalog.require(cardId);
      counts.update(card.baseCardId, (n) => n + count, ifAbsent: () => count);
      held.update(_Slot.of(card), (n) => n + count, ifAbsent: () => count);
    }
    final size = catalog.rules.minDeckSize;
    var left = size - start.mainDeckCount;
    if (left <= 0) {
      return start;
    }
    final fit = CardFit([
      leader,
      for (final entry in start.mainDeck) catalog.require(entry.cardId),
    ]);
    final scores = {
      for (final card in _candidates(start, format, avoid, owned).keys)
        ?_printingFor(card, format): worth(card, leader) + 4 * fit.of(card),
    };
    final ranked = scores.keys.toList()
      ..sort((a, b) {
        final difference = scores[b]!.compareTo(scores[a]!);
        return difference != 0 ? difference : a.id.compareTo(b.id);
      });
    final added = <String, int>{};
    void take(Iterable<CardDefinition> cards, int wanted) {
      var missing = min(wanted, left);
      for (final card in cards) {
        final has = counts[card.baseCardId] ?? 0;
        final room = _most(card.baseCardId, format, owned);
        final count = min(missing, room - has);
        if (count > 0) {
          counts[card.baseCardId] = has + count;
          added.update(card.id, (n) => n + count, ifAbsent: () => count);
          missing -= count;
          left -= count;
        }
      }
    }

    for (final slot in _Slot.values) {
      final wanted = (size * slot.share).round() - (held[slot] ?? 0);
      take(ranked.where(slot.holds), wanted);
    }
    // Whatever a slot had too few cards for goes to the others.
    take(ranked, left);
    if (left > 0) {
      throw ArgumentError.value(start.name, 'start', 'Too few cards fit it.');
    }
    return DeckList(
      name: start.name,
      leaderId: start.leaderId,
      mainDeck: [
        for (final DeckEntry(:cardId, :count) in start.mainDeck)
          DeckEntry(cardId: cardId, count: count + (added.remove(cardId) ?? 0)),
        for (final MapEntry(:key, :value) in added.entries)
          DeckEntry(cardId: key, count: value),
      ],
    );
  }

  /// How many cards could come into [start], with the limits of [complete]. If
  /// that is fewer than it lacks, it cannot become a whole deck.
  int roomFor(
    DeckList start, {
    GameFormat? format,
    Set<String> avoid = const {},
    Map<String, int>? owned,
  }) => _candidates(
    start,
    format,
    avoid,
    owned,
  ).values.fold(0, (sum, more) => sum + more);

  /// What can come into [start], and how many copies more of each. Of two cards
  /// that may not be together, only the one is there that leaves more to choose
  /// from, or else the better one.
  Map<CardDefinition, int> _candidates(
    DeckList start,
    GameFormat? format,
    Set<String> avoid,
    Map<String, int>? owned,
  ) {
    final leader = catalog.require(start.leaderId);
    final counts = <String, int>{};
    for (final DeckEntry(:cardId, :count) in start.mainDeck) {
      counts.update(
        normalizeBaseCardId(cardId),
        (n) => n + count,
        ifAbsent: () => count,
      );
    }
    final beside = {leader.baseCardId, ...counts.keys};
    final cards = <String, CardDefinition>{};
    final more = <String, int>{};
    for (final card in cardsFor(leader)) {
      final base = card.baseCardId;
      if (avoid.contains(base) ||
          _printingFor(card, format) == null ||
          (format?.foesOf(base, beside).isNotEmpty ?? false)) {
        continue;
      }
      final room = _most(base, format, owned) - (counts[base] ?? 0);
      if (room > 0) {
        cards[base] = card;
        more[base] = room;
      }
    }
    if (format != null) {
      int lossOf(String base) => format
          .foesOf(base, cards.keys)
          .fold(0, (sum, foe) => sum + more[foe]!);
      for (final (a, b) in format.bannedPairs) {
        // A card in the deck stays, and its foes have gone above.
        if (!cards.containsKey(a) || !cards.containsKey(b)) continue;
        final gains = (more[a]! - lossOf(a)).compareTo(more[b]! - lossOf(b));
        final isFirstBetter = gains != 0
            ? gains > 0
            : worth(cards[a]!, leader) >= worth(cards[b]!, leader);
        cards.remove(isFirstBetter ? b : a);
      }
    }
    return {
      for (final MapEntry(:key, :value) in cards.entries) value: more[key]!,
    };
  }

  /// How many copies of [base] a deck can have.
  int _most(String base, GameFormat? format, Map<String, int>? owned) {
    final allowed = catalog.maxCopiesFor(base, format: format);
    return owned == null ? allowed : min(allowed, owned[base] ?? 0);
  }

  /// Different ways to complete [start], among which matches can choose, with
  /// that of [complete] first.
  ///
  /// The others build on [models], decks that people play: one takes the cards
  /// that most of them have, and up to [most] take what they can from a single
  /// one. A deck for a Leader that nobody plays wins more often that way, because
  /// what is printed on a card says little about how good it is.
  List<DeckList> drafts(
    DeckList start, {
    required Iterable<DeckList> models,
    int most = 8,
    GameFormat? format,
    Set<String> avoid = const {},
    Map<String, int>? owned,
  }) {
    final drafts = [
      complete(start, format: format, avoid: avoid, owned: owned),
    ];
    final size = catalog.rules.minDeckSize;
    if (start.mainDeckCount >= size) {
      return drafts;
    }
    final leader = catalog.require(start.leaderId);
    final fit = CardFit([
      leader,
      for (final entry in start.mainDeck) catalog.require(entry.cardId),
    ]);
    final cards = {
      for (final card in cardsFor(leader))
        if (!avoid.contains(card.baseCardId)) card.baseCardId: card,
    };
    // Copies of each card, by its base ID, that a deck for the Leader may take.
    Map<String, int> usable(DeckList model) {
      final copies = <String, int>{};
      for (final DeckEntry(:cardId, :count) in model.mainDeck) {
        final base = normalizeBaseCardId(cardId);
        if (cards.containsKey(base)) {
          copies.update(base, (n) => n + count, ifAbsent: () => count);
        }
      }
      return copies;
    }

    final popular = <String, int>{};
    final useful = <(int, Map<String, int>)>[];
    for (final model in models) {
      final copies = usable(model);
      for (final MapEntry(:key, :value) in copies.entries) {
        popular.update(key, (n) => n + value, ifAbsent: () => value);
      }
      final count = copies.values.fold(0, (sum, n) => sum + n);
      if (count >= size * 0.4) {
        useful.add((count + (model.leaderId == leader.id ? size : 0), copies));
      }
    }
    final byUse = useful.indexed.toList()
      ..sort((a, b) {
        final difference = b.$2.$1.compareTo(a.$2.$1);
        return difference != 0 ? difference : a.$1.compareTo(b.$1);
      });

    // [start] with up to [size] cards of [copies], those that [rank] puts first.
    // `null` if they leave too few others to fill it.
    DeckList? extended(
      Map<String, int> copies,
      int size,
      double Function(String base) rank,
    ) {
      final counts = <String, int>{};
      final rows = <String, int>{};
      for (final DeckEntry(:cardId, :count) in start.mainDeck) {
        rows.update(cardId, (n) => n + count, ifAbsent: () => count);
        counts.update(
          normalizeBaseCardId(cardId),
          (n) => n + count,
          ifAbsent: () => count,
        );
      }
      final beside = {leader.baseCardId, ...counts.keys};
      final ranks = {for (final base in copies.keys) base: rank(base)};
      final order = copies.keys.toList()
        ..sort((a, b) {
          final difference = ranks[b]!.compareTo(ranks[a]!);
          return difference != 0 ? difference : a.compareTo(b);
        });
      var left = size - start.mainDeckCount;
      for (final base in order) {
        final card = _printingFor(cards[base]!, format);
        final count = [
          left,
          copies[base]!,
          _most(base, format, owned) - (counts[base] ?? 0),
        ].reduce(min);
        if (card != null &&
            count > 0 &&
            (format?.foesOf(base, beside).isEmpty ?? true)) {
          rows.update(card.id, (n) => n + count, ifAbsent: () => count);
          beside.add(base);
          left -= count;
        }
      }
      final begun = DeckList(
        name: start.name,
        leaderId: start.leaderId,
        mainDeck: [
          for (final MapEntry(:key, :value) in rows.entries)
            DeckEntry(cardId: key, count: value),
        ],
      );
      final room = roomFor(begun, format: format, avoid: avoid, owned: owned);
      return room < catalog.rules.minDeckSize - begun.mainDeckCount
          ? null
          : complete(begun, format: format, avoid: avoid, owned: owned);
    }

    double fitOf(String base) => fit.of(cards[base]!);
    final copies = catalog.rules.copies;
    drafts.addAll([
      if (popular.isNotEmpty)
        ?extended(
          popular.map((base, _) => MapEntry(base, copies)),
          (size * 0.7).round(),
          (base) => popular[base]! / copies + fitOf(base),
        ),
      for (final (_, (_, usable)) in byUse.take(most))
        ?extended(usable, size, fitOf),
    ]);
    final seen = <String>{};
    return [
      for (final draft in drafts)
        if (seen.add((draft.expandMainDeck()..sort()).join(' '))) draft,
    ];
  }

  /// The first printing of [card] that [format] allows.
  CardDefinition? _printingFor(CardDefinition card, GameFormat? format) {
    bool isAllowed(CardDefinition printing) =>
        format == null ||
        format.packIds.isEmpty ||
        format.allowsPack(catalog.packIdFor(printing.id) ?? '');
    return isAllowed(card)
        ? card
        : catalog.manifest.cards
              .where((c) => c.baseCardId == card.baseCardId && isAllowed(c))
              .firstOrNull;
  }

  /// [count] different cards to offer to somebody who plays [leader], without
  /// those in [except]. Cards that share a trait with the Leader come up more
  /// often, and cards without any effect less often.
  List<CardDefinition> offers({
    required CardDefinition leader,
    required int seed,
    int count = 3,
    Set<String> except = const {},
  }) {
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

  static _Slot of(CardDefinition card) =>
      values.firstWhere((slot) => slot.holds(card));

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

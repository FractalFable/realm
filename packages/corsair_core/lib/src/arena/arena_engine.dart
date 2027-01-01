import 'dart:math';

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../card_fit.dart';
import '../deck.dart';
import '../deck_forge.dart';
import '../leader_needs.dart';
import '../match_terms.dart';
import '../rng.dart';
import '../simulation/match_simulation.dart' show simulationSeed;
import '../solo_bot.dart';
import 'arena_run.dart';
import 'arena_step.dart';

/// Copies that come with each card that a player takes in the arena.
const int copiesPerPick = 2;

/// Cards, or Leaders, from which a player chooses one.
const int arenaOffers = 3;

/// In the draft, the first offer and every one after so many is a rare one.
const int picksPerRareOffer = 8;

/// What the player has to do next in a run.
enum ArenaStage {
  /// Choose a Leader.
  leader,

  /// Choose cards until the deck is full.
  draft,

  /// Trade cards of the deck for new ones, or keep it as it is.
  trade,

  /// Play the next match.
  match,

  /// Nothing. The run has ended.
  over,
}

/// How special a card is, or the best one of an offer. All cards of an offer are
/// about as rare, as long as there are enough of them.
enum ArenaTier {
  /// Common and uncommon cards, and those of which nobody knows.
  normal,
  rare,
  superRare,
  secretRare;

  static ArenaTier _of(CardRarity? rarity) => switch (rarity) {
    null || .common || .uncommon => normal,
    .rare => rare,
    .superRare => superRare,
    .secretRare => secretRare,
  };
}

/// Cards from which a player takes one.
@immutable
class const ArenaOffer({
  required final ArenaTier tier,
  required final List<CardDefinition> cards,
});

/// A match of a run, ready to be played.
@immutable
class const ArenaMatch({
  /// Differs for each match of each run.
  required final String id,
  required final DeckList deck,
  required final DeckList opponentDeck,
  required final BotDifficulty difficulty,
  required final MatchTerms terms,
  required final int seed,
});

/// The rules of the arena: a player drafts a deck, plays until they have won
/// [maxArenaWins] matches or lost [maxArenaLosses], and trades a few cards after
/// each one. Opponents have drafted by the same rules, and have won as often.
///
/// Each step takes a run and gives back the next one. A step that is not
/// possible, such as a second tap on the same card, gives back the same run.
class ArenaEngine {
  /// Creates an [ArenaEngine] for the cards of [catalog].
  ArenaEngine(this.catalog) : _forge = DeckForge(catalog);

  /// All cards.
  final CardCatalog catalog;

  final DeckForge _forge;

  /// Cards in a whole deck.
  int get deckSize => catalog.rules.minDeckSize;

  /// Leaders with enough cards to choose from. Empty if there are none.
  late final List<CardDefinition> leaders = [
    for (final leader in _forge.leadersFor(null))
      if (deckSize > catalog.rules.dealt(leader.life!) &&
          // Enough different ones for the last pick and the trades to be a
          // choice, too. Many copies of one card are none.
          _offeredTo(leader).fold(
                0,
                (sum, card) => sum + min(_most(card), catalog.rules.copies),
              ) >=
              deckSize * 1.25)
        leader,
  ];

  /// The cards that can come up for [leader]: those that the deck may have and
  /// that do something in it, see [isDeadWith].
  List<CardDefinition> _offeredTo(CardDefinition leader) =>
      _offered[leader.id] ??= [
        for (final card in _forge.cardsFor(leader))
          if (!isDeadWith(card, leader)) card,
      ];

  final Map<String, List<CardDefinition>> _offered = {};

  int _most(CardDefinition card) =>
      min(deckSize, catalog.maxCopiesFor(card.baseCardId));

  // ---------------------------------------------------------------------------
  // Looking things up
  // ---------------------------------------------------------------------------

  /// What the player of [run] has to do next.
  ArenaStage stageOf(ArenaRun run) => switch (run) {
    ArenaRun(isOver: true) => .over,
    ArenaRun(leaderId: null) => .leader,
    // Also in the middle of a run, if cards of the deck are gone.
    _ when run.deckSize < deckSize => .draft,
    ArenaRun(trades: > 0) => .trade,
    _ => .match,
  };

  /// The Leaders from whom the player of [run] chooses one.
  List<CardDefinition> leaderOffers(ArenaRun run) =>
      _rng(run, 1).shuffle(leaders).$1.take(arenaOffers).toList();

  /// The cards from which the player of [run] takes one now, or `null` if there
  /// is nothing to take.
  ArenaOffer? offerIn(ArenaRun run) {
    final stage = stageOf(run);
    if (stage != .draft && stage != .trade) {
      return null;
    }
    final isRare = stage == .draft
        ? run.steps % picksPerRareOffer == 0
        : run.wonLast;
    final (roll, _) = _rng(run, 100 + run.steps * 2).nextInt(100);
    final tier = switch (roll) {
      _ when isRare => switch (roll) {
        < 70 => ArenaTier.rare,
        < 92 => ArenaTier.superRare,
        _ => ArenaTier.secretRare,
      },
      < 82 => ArenaTier.normal,
      < 95 => ArenaTier.rare,
      < 99 => ArenaTier.superRare,
      _ => ArenaTier.secretRare,
    };
    final leader = catalog.require(run.leaderId!);
    final tiers = _tiersFor(leader);
    final open = [
      for (final card in _offeredTo(leader))
        if ((run.deck[card.id] ?? 0) < _most(card)) card,
    ];
    // With too few cards of that tier, lower ones fill the offer, and then
    // higher ones. In a rare offer, normal cards come last.
    final cards = <CardDefinition>[];
    for (final next in [
      for (var index = tier.index; index > 0; index--) ArenaTier.values[index],
      if (!isRare) ArenaTier.normal,
      ...ArenaTier.values.skip(tier.index + 1),
      if (isRare) ArenaTier.normal,
    ]) {
      final fitting = [
        for (final card in open)
          if (tiers[card] == next) card,
      ];
      cards.addAll(
        DeckForge(catalog, cards: fitting).offers(
          leader: leader,
          seed: _rng(run, 101 + run.steps * 2).state,
          count: arenaOffers - cards.length,
        ),
      );
    }
    return cards.isEmpty
        ? null
        : ArenaOffer(
            tier:
                ArenaTier.values[[for (final card in cards) tiers[card]!.index]
                    .reduce(max)],
            cards: List.unmodifiable(cards),
          );
  }

  /// How special the card with [id] is in a deck of [run].
  ArenaTier tierOf(ArenaRun run, String id) =>
      _tiersFor(catalog.require(run.leaderId!))[catalog.require(id)] ?? .normal;

  final Map<String, Map<CardDefinition, ArenaTier>> _tiers = {};

  /// The cards for [leader]. If their packs say nothing about rarity, the
  /// quarter that looks best counts as rare.
  Map<CardDefinition, ArenaTier> _tiersFor(CardDefinition leader) =>
      _tiers[leader.id] ??= () {
        final cards = _forge.cardsFor(leader);
        if (cards.any((card) => card.rarity != null)) {
          return {for (final card in cards) card: ArenaTier._of(card.rarity)};
        }
        final best = [...cards]
          ..sort((a, b) {
            final difference = DeckForge.worth(
              b,
              leader,
            ).compareTo(DeckForge.worth(a, leader));
            return difference != 0 ? difference : a.id.compareTo(b.id);
          });
        final rare = best.take((cards.length / 4).ceil()).toSet();
        return {
          for (final card in cards)
            card: rare.contains(card) ? ArenaTier.rare : ArenaTier.normal,
        };
      }();

  /// How many copies the player of [run] gets if they take the card with [id].
  int copiesOf(ArenaRun run, String id) {
    final room = _most(catalog.require(id)) - (run.deck[id] ?? 0);
    final free = stageOf(run) == .draft ? deckSize - run.deckSize : room;
    return max(0, [copiesPerPick, room, free].reduce(min));
  }

  /// The deck of [run]. Only [forMatch] does it know when its cards joined it: a
  /// deck that the player saves does not grow any more.
  DeckList deckOf(
    ArenaRun run, {
    String name = 'Arena',
    bool forMatch = false,
  }) => DeckList(
    name: name,
    leaderId: run.leaderId!,
    mainDeck: [
      for (final MapEntry(:key, :value) in run.deck.entries)
        DeckEntry(
          cardId: key,
          count: value,
          joined: forMatch ? run.joined[key] : null,
        ),
    ],
  );

  /// [run] without what the cards of today no longer have, or `null` if it
  /// cannot go on with them. A deck that lost cards gets new ones in a draft.
  /// Cards that would no longer be offered stay.
  ArenaRun? repaired(ArenaRun run) {
    if (leaders.isEmpty) {
      return null;
    }
    final id = run.leaderId;
    if (id == null) {
      return run;
    }
    final leader = leaders.where((leader) => leader.id == id).firstOrNull;
    if (leader == null) {
      return null;
    }
    final cards = {for (final card in _forge.cardsFor(leader)) card.id: card};
    final deck = {
      for (final MapEntry(:key, :value) in run.deck.entries)
        if (cards[key] case final card? when value > 0)
          key: min(value, _most(card)),
    };
    final next = run.copyWith(deck: deck);
    return next.deckSize > deckSize ? null : next;
  }

  // ---------------------------------------------------------------------------
  // Steps
  // ---------------------------------------------------------------------------

  /// Takes the Leader with [id], one of [leaderOffers].
  ArenaRun chooseLeader(ArenaRun run, String id) =>
      stageOf(run) == .leader &&
          leaderOffers(run).any((leader) => leader.id == id)
      ? run.copyWith(leaderId: id)
      : run;

  /// Does [step] in [run], as the player decided it when they had answered [seen]
  /// offers. One that was meant for an earlier offer changes nothing, so a step
  /// can be sent again if nobody knows whether it arrived.
  ArenaRun take(ArenaRun run, ArenaStep step, {required int seen}) =>
      switch (step) {
        RetireFromArena() => retire(run),
        _ when seen != run.steps => run,
        ChooseArenaLeader(:final leaderId) => chooseLeader(run, leaderId),
        PickArenaCard(:final cardId) => pick(run, cardId),
        TradeArenaCard(:final takes, :final gives) => trade(
          run,
          takes: takes,
          gives: gives,
        ),
        SkipArenaTrade() => skipTrade(run),
      };

  bool _isOffered(ArenaRun run, String id) =>
      offerIn(run)?.cards.any((card) => card.id == id) ?? false;

  /// Takes the card with [id] from the offer of the draft.
  ArenaRun pick(ArenaRun run, String id) =>
      stageOf(run) == .draft && _isOffered(run, id)
      ? run.copyWith(
          deck: {...run.deck, id: (run.deck[id] ?? 0) + copiesOf(run, id)},
          joined: _joinedBy(run, id),
          steps: run.steps + 1,
        )
      : run;

  /// [ArenaRun.joined] once the card with [id] has come.
  static Map<String, int> _joinedBy(ArenaRun run, String id) =>
      switch (run.wins + run.losses) {
        0 => run.joined,
        final matches => {...run.joined, id: matches},
      };

  /// How many copies of [gives] leave the deck of [run] for [takes], and how
  /// many come: always as many.
  int copiesToTrade(
    ArenaRun run, {
    required String takes,
    required String gives,
  }) => takes == gives ? 0 : min(copiesOf(run, takes), run.deck[gives] ?? 0);

  /// Puts [takes], one of the cards on offer, in the place of [gives].
  ArenaRun trade(ArenaRun run, {required String takes, required String gives}) {
    if (stageOf(run) != .trade || !_isOffered(run, takes)) {
      return run;
    }
    final count = copiesToTrade(run, takes: takes, gives: gives);
    if (count == 0) {
      return run;
    }
    final left = run.deck[gives]! - count;
    return run.copyWith(
      deck: {
        for (final MapEntry(:key, :value) in run.deck.entries)
          if (key != gives) key: value else if (left > 0) key: left,
        takes: (run.deck[takes] ?? 0) + count,
      },
      joined: _joinedBy(
        left > 0 ? run : run.copyWith(joined: {...run.joined}..remove(gives)),
        takes,
      ),
      steps: run.steps + 1,
      trades: run.trades - 1,
    );
  }

  /// Takes nothing from this offer after a match.
  ArenaRun skipTrade(ArenaRun run) => stageOf(run) == .trade
      ? run.copyWith(steps: run.steps + 1, trades: run.trades - 1)
      : run;

  /// Ends the run early.
  ArenaRun retire(ArenaRun run) =>
      run.isOver ? run : run.copyWith(hasRetired: true);

  // ---------------------------------------------------------------------------
  // Matches
  // ---------------------------------------------------------------------------

  /// How many cards a player may trade after a match. A win brings a rare
  /// offer, and a loss more offers.
  static int tradesAfter({required bool hasWon}) => hasWon ? 1 : 3;

  /// The ID of the next match of [run], or `null` if it is not time for one.
  String? matchIdOf(ArenaRun run) => stageOf(run) == .match
      ? 'arena1_${run.seed}_${run.wins}_${run.losses}'
      : null;

  /// The next match of [run], or `null` if it is not time for one.
  ArenaMatch? match(ArenaRun run) {
    final id = matchIdOf(run);
    if (id == null) {
      return null;
    }
    final number = run.wins + run.losses;
    return ArenaMatch(
      id: id,
      deck: deckOf(run, forMatch: true),
      opponentDeck: _opponentDeck(run),
      difficulty: .planning,
      // Its decks are no decks of the player, so it does not count for the win
      // rates.
      terms: const MatchTerms(freeDecks: true),
      seed: _rng(run, 10 + number).state,
    );
  }

  /// The run after the match with [matchId]. One that was counted already
  /// changes nothing.
  ArenaRun finishMatch(
    ArenaRun run, {
    required String matchId,
    required bool hasWon,
  }) {
    if (matchId != matchIdOf(run)) {
      return run;
    }
    final next = run.copyWith(
      wins: run.wins + (hasWon ? 1 : 0),
      losses: run.losses + (hasWon ? 0 : 1),
      wonLast: hasWon,
    );
    return next.isOver
        ? next
        : next.copyWith(trades: tradesAfter(hasWon: hasWon));
  }

  /// A deck that somebody has drafted who has won as often as the player of
  /// [run]. Those who win more have chosen better.
  DeckList _opponentDeck(ArenaRun run) {
    final number = run.wins + run.losses;
    final others = [
      for (final leader in leaders)
        if (leader.id != run.leaderId) leader,
    ];
    final (order, _) = _rng(run, 2).shuffle(others.isEmpty ? leaders : others);
    final leader = order[number % order.length];
    var other = ArenaRun(
      seed: _rng(run, 40 + number).state,
      leaderId: leader.id,
    );
    while (stageOf(other) == .draft) {
      final offer = offerIn(other)!;
      other = pick(other, choiceIn(other, offer, wins: run.wins).id);
    }
    for (var win = 0; win < run.wins; win++) {
      other = other.copyWith(trades: 1, wonLast: true);
      final takes = choiceIn(other, offerIn(other)!, wins: run.wins);
      final gives = other.deck.keys
          .where((id) => id != takes.id)
          .reduce(
            (a, b) =>
                DeckForge.worth(catalog.require(b), leader) <
                    DeckForge.worth(catalog.require(a), leader)
                ? b
                : a,
          );
      final next = trade(other, takes: takes.id, gives: gives);
      other = identical(next, other) ? skipTrade(other) : next;
    }
    return deckOf(other, name: leader.name);
  }

  /// The card that a bot takes from [offer] for the deck of [run]. The more
  /// [wins] it has, the less it leaves to chance.
  CardDefinition choiceIn(ArenaRun run, ArenaOffer offer, {required int wins}) {
    final leader = catalog.require(run.leaderId!);
    final fit = CardFit([leader, ...run.deck.keys.map(catalog.require)]);
    final expensive = [
      for (final MapEntry(:key, :value) in run.deck.entries)
        if ((catalog.require(key).cost ?? 0) >= 5) value,
    ].fold(0, (sum, count) => sum + count);
    final hasManyExpensive = expensive >= deckSize * 0.25;
    var rng = _rng(run, 5000 + run.steps);
    CardDefinition? best;
    var most = double.negativeInfinity;
    for (final card in offer.cards) {
      final (roll, next) = rng.nextInt(1000);
      rng = next;
      final score =
          DeckForge.worth(card, leader) +
          3 * fit.of(card) -
          (hasManyExpensive && (card.cost ?? 0) >= 5 ? 4 : 0) +
          roll / 1000 * 6 * (1 - min(wins, maxArenaWins) / maxArenaWins);
      if (score > most) {
        best = card;
        most = score;
      }
    }
    return best!;
  }

  static SeededRng _rng(ArenaRun run, int purpose) =>
      SeededRng(simulationSeed(run.seed, purpose));
}

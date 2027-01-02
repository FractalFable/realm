import 'dart:math';

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../deck_forge.dart';
import '../game_rules.dart';
import '../match_terms.dart';
import '../rng.dart';
import '../simulation/match_simulation.dart' show simulationSeed;
import '../solo_bot.dart';
import 'card_upgrade.dart';
import 'default_voyage.dart';
import 'place_picture.dart';
import 'voyage_content.dart';
import 'voyage_map.dart';
import 'voyage_progress.dart';
import 'voyage_run.dart';

/// Lives at the start, and the most that a player can have.
const int maxVoyageLives = 3;

/// Cards in the first deck.
const int voyageStartSize = 36;

/// Most Life that a Leader can have, however many treasures add some, so that
/// it always fits the deck.
const int maxVoyageLife = 15;

/// Copies that come with each new card.
const int copiesPerOffer = 2;

/// Prices at a market, before [VoyageEngine.priceIn].
abstract final class VoyagePrices {
  /// A normal card.
  static const int card = 40;

  /// A card that exists only in voyages.
  static const int customCard = 75;

  /// A treasure.
  static const int treasure = 90;

  /// An upgrade of one card.
  static const int upgrade = 60;

  /// Taking one card out of the deck.
  static const int removal = 45;
}

/// Gold on an island whose treasure the player would find, but who has them all.
const int goldForTreasure = 60;

/// A fight, ready to be played.
@immutable
class const VoyageFight({
  /// Differs for each fight and each attempt.
  required final String id,
  required final VoyageOpponent opponent,

  /// All cards, with the upgraded ones of both sides.
  required final CardCatalog catalog,
  required final DeckList playerDeck,
  required final DeckList opponentDeck,
  required final MatchTerms terms,
  required final BotDifficulty difficulty,
  required final int seed,

  /// The treasures of the player that do something in this fight.
  required final List<Treasure> playerTreasures,

  /// What the opponent has on top of a normal deck.
  required final List<Treasure> opponentTreasures,

  /// How many different cards of the opponent are upgraded.
  required final int opponentUpgrades,

  /// How much more power the Leader and the Characters of the opponent have,
  /// because a survival run has come so far.
  final int opponentPower = 0,
}) {
  /// The most Energy that the player can have.
  int get energyLimit =>
      catalog.energyOf(catalog.require(playerDeck.leaderId)) +
      terms.p1.moreEnergy;
}

/// How strong opponents are at some point of a voyage.
@immutable
class const _Strength({
  required final double deck,
  final int life = 0,
  final int upgrades = 0,
  final int treasures = 0,
  final int customCards = 0,
  final int power = 0,
}) {
  /// The same after [seas] more seas than a voyage has. It has no limit, so that
  /// each survival run ends.
  _Strength after(int seas) => _Strength(
    deck: deck,
    life: life + seas,
    upgrades: upgrades + 3 * seas,
    treasures: treasures + min(seas, 3),
    customCards: customCards + min(seas, 4),
    power: 1000 * seas,
  );

  /// The same on [level], for a fight of [kind]. See [VoyageEngine.rulesOf].
  _Strength on(int level, FightKind kind) => _Strength(
    deck: deck,
    life: level < 6 || kind == .fight ? life : life + 1,
    upgrades: level < 2 ? upgrades : upgrades + 1,
    treasures: level < 4 || kind == .fight ? treasures : treasures + 1,
    customCards: customCards,
    power: power,
  );
}

/// The rules of voyages. Each step takes a run and gives back the next one.
///
/// A step that is not possible, such as a second tap on the same reward, gives
/// back the same run.
class VoyageEngine {
  /// Creates a [VoyageEngine] for the cards of [base].
  ///
  /// Without [content] it takes that of the first pack that brings some, and
  /// else the built-in one.
  factory VoyageEngine(CardCatalog base, {VoyageContent? content}) {
    final pack = content == null
        ? base.packs.where((pack) => pack.voyage != null).firstOrNull
        : null;
    final given = content ?? pack?.voyage ?? defaultVoyage;
    final inPack = pack == null
        ? base.byId.keys.toSet()
        : {for (final card in pack.cards) card.id};
    final pool = [
      for (final id in given.pool.isEmpty ? inPack : given.pool)
        if (base[id] case final card? when !card.isUnscripted) card,
    ];
    final word = base.manifest.resourceLabel;
    final filled = VoyageContent(
      pool: {for (final card in pool) card.id},
      leaders: given.leaders,
      cards: identical(given, defaultVoyage)
          ? [for (final card in given.cards) _withWord(card, word)]
          : given.cards,
      upgrades: given.upgrades,
      treasures: [
        for (final treasure
            in given.treasures.isEmpty ? defaultTreasures : given.treasures)
          treasure.withWord(word),
      ],
      opponents: given.opponents,
      encounters: given.encounters.isEmpty
          ? defaultEncounters
          : given.encounters,
      seas: given.seas.isEmpty ? defaultSeas : given.seas,
      starts: given.starts,
      places: given.places,
    );
    return VoyageEngine._(
      base,
      filled,
      DeckForge(base, cards: pool),
      DeckForge(base, cards: filled.cards),
    );
  }

  VoyageEngine._(this.base, this.content, this._forge, this._customForge);

  /// The cards as printed, without those that exist only in voyages.
  final CardCatalog base;

  /// What voyages bring.
  final VoyageContent content;

  final DeckForge _forge;
  final DeckForge _customForge;

  late final Map<String, CardDefinition> _customCards = {
    for (final card in content.cards) card.id: _asCustom(card),
  };

  /// A custom [card] either borrows the picture of a normal one or has its own,
  /// which is only art. Without any, the card is drawn with all of its words.
  CardDefinition _asCustom(CardDefinition card) {
    final picture = base.imageUriFor(card);
    final pictured = _byPicture[picture];
    return card.asCustom(
      pictured: pictured,
      isBare: picture != null && pictured == null,
    );
  }

  /// The normal cards by their pictures, which those of voyages can borrow.
  late final Map<Uri?, CardDefinition> _byPicture = {
    for (final card in base.byId.values) ?base.imageUriFor(card): card,
  };

  late final Map<String, Treasure> _treasures = {
    for (final treasure in content.treasures) treasure.id: treasure,
  };

  static CardDefinition _withWord(CardDefinition card, String energy) =>
      CardDefinition.fromJson({
        ...card.toJson(),
        'effectText': card.effectText.replaceAll('Energy', energy),
      });

  late final List<CardUpgrade> _standardUpgrades = [
    for (final upgrade in standardUpgrades)
      upgrade.withWord(base.manifest.resourceLabel),
  ];

  List<CardUpgrade> _standardUpgradesFor(CardDefinition card) => [
    for (final upgrade in _standardUpgrades)
      if (isUpgradeFor(upgrade, card)) upgrade,
  ];

  /// Leaders that a voyage can start with. There are none if the rules of the
  /// game deal so many cards that small decks are not enough.
  late final List<CardDefinition> leaders = [
    for (final id in content.leaders.isEmpty ? content.pool : content.leaders)
      if (base[id] case final card? when _canLead(card)) card,
  ];

  bool _canLead(CardDefinition card) =>
      card.type == .leader &&
      _forge.cardsFor(card).length >= 12 &&
      base.rules.dealt(maxVoyageLife) < minVoyageDeckSize;

  /// Those of [leaders] that exist only in voyages, and can lead one. The
  /// player has to beat them first: see [unlockedIn].
  List<CardDefinition> customLeaders(Set<String> leaders) => [
    for (final card in _customCards.values)
      if (leaders.contains(card.id) && _canLead(card)) card,
  ];

  // ---------------------------------------------------------------------------
  // Looking things up
  // ---------------------------------------------------------------------------

  /// The card with [id] as printed, also one that exists only in voyages.
  CardDefinition card(String id) => _customCards[id] ?? base.require(id);

  /// Whether the card with [id] exists only in voyages.
  bool isCustom(String id) => _customCards.containsKey(id);

  /// The treasure with [id].
  Treasure treasure(String id) => _treasures[id]!;

  /// The encounter with [id].
  VoyageEncounter encounter(String id) =>
      content.encounters.firstWhere((encounter) => encounter.id == id);

  /// The map of the sea where [run] is.
  VoyageMap mapOf(VoyageRun run) => .of(seed: run.seed, sea: run.sea);

  /// The card with [id] as it is in the deck of [run], or would be if the
  /// player took it: with its upgrades and what the treasures do to it.
  CardDefinition cardIn(VoyageRun run, String id) {
    final printed = card(id);
    return upgradedCard(printed, [
      for (final upgradeId in run.upgrades[id] ?? const <String>[])
        ?_upgrade(id, upgradeId),
      ..._fromTreasures(printed, [...run.treasures.map(treasure)]),
    ]);
  }

  /// The Leader of [run], with what the treasures do to it.
  CardDefinition leaderIn(VoyageRun run) =>
      _leaderWith(card(run.leaderId), [...run.treasures.map(treasure)]);

  CardDefinition _leaderWith(
    CardDefinition leader,
    List<Treasure> treasures, {
    int life = 0,
    int power = 0,
  }) {
    final upgrades = [for (final treasure in treasures) ?treasure.leader];
    final most = maxVoyageLife - upgradedCard(leader, upgrades).life!;
    final change = min(life, most);
    return upgradedCard(leader, [
      ...upgrades,
      if (change != 0)
        CardUpgrade(
          // With a dot, which no treasure can have in its ID.
          id: change > 0 ? 'life.$change' : 'less.${-change}',
          name: 'Voyage',
          text: '${change > 0 ? '+' : ''}$change ${base.words.life}.',
          life: change,
        ),
      ?_morePower(leader, power),
    ]);
  }

  /// [power] on top for a [card] of an opponent, or `null` if it gets none.
  static CardUpgrade? _morePower(CardDefinition card, int power) =>
      power == 0 || (card.type != .leader && card.type != .character)
      ? null
      : CardUpgrade(
          // With a dot, as for the Life of a Leader.
          id: 'power.$power',
          name: 'Survival',
          text: '+$power power.',
          power: power,
        );

  static List<CardUpgrade> _fromTreasures(
    CardDefinition printed,
    List<Treasure> treasures,
  ) => [
    for (final treasure in treasures)
      if (treasure.cards case final upgrade?
          when treasure.matcher.matches(printed))
        upgrade,
  ];

  CardUpgrade? _upgrade(String cardId, String upgradeId) => [
    ...?content.upgrades[cardId],
    ..._standardUpgrades,
  ].where((upgrade) => upgrade.id == upgradeId).firstOrNull;

  /// Up to three upgrades to choose from for the card with [id], always in
  /// the same order until it gets one. Empty if it cannot be upgraded any more.
  List<CardUpgrade> upgradesFor(VoyageRun run, String id) {
    final has = run.upgrades[id] ?? const <String>[];
    if (has.length >= maxUpgradesPerCard || !run.deck.containsKey(id)) {
      return const [];
    }
    final own = [
      for (final upgrade in content.upgrades[id] ?? const <CardUpgrade>[])
        if (!has.contains(upgrade.id)) upgrade,
    ];
    final text = '$id/${has.length}';
    var hash = 17;
    for (final unit in text.codeUnits) {
      hash = (hash * 31 + unit) % 0x7FFFFFFF;
    }
    final (others, _) = SeededRng(simulationSeed(run.seed, hash))
        .shuffle(_standardUpgrades);
    // Treasures count too: Rush is no help to a card that has it from one.
    final now = cardIn(run, id);
    return [
      ...own,
      for (final upgrade in others)
        if (isUpgradeFor(upgrade, now)) upgrade,
    ].take(3).toList();
  }

  /// Whether the player can take the card with [id] out of the deck.
  bool canRemove(VoyageRun run, String id) =>
      run.deck.containsKey(id) &&
      run.deckSize - run.deck[id]! >= minVoyageDeckSize;

  /// Whether the player can afford [choice] and, if it costs something, gets
  /// anything for it.
  bool canChoose(VoyageRun run, EncounterChoice choice) {
    // The player has to be able to pay without luck, too.
    for (final part in [choice, ?choice.otherwise]) {
      if (run.gold + part.gold < 0 || run.lives + part.lives < 1) {
        return false;
      }
    }
    return choice.isFree ||
        !choice.promises ||
        choice.gold > 0 ||
        (choice.lives > 0 && run.lives < maxVoyageLives) ||
        _treasureOffers(run, choice.treasures).isNotEmpty ||
        _customOffers(run, choice.customCards).isNotEmpty ||
        _cardOffers(run, choice.cards).isNotEmpty ||
        (choice.upgrades > 0 &&
            run.deck.keys.any((id) => upgradesFor(run, id).isNotEmpty));
  }

  /// The price of the card with [id] in [run].
  int priceOf(VoyageRun run, String id) =>
      priceIn(run, isCustom(id) ? VoyagePrices.customCard : VoyagePrices.card);

  /// What something for [price], one of the [VoyagePrices], costs in [run].
  /// It goes in steps of 5.
  int priceIn(VoyageRun run, int price) =>
      run.level < 5 ? price : (price * 1.25 / 5).round() * 5;

  // ---------------------------------------------------------------------------
  // The start
  // ---------------------------------------------------------------------------

  /// Three Leaders to choose from for a voyage with [seed].
  List<CardDefinition> startLeaders(int seed) =>
      _pick(leaders, 3, SeededRng(simulationSeed(seed, 1)));

  /// What gets harder on [level], as sentences. The rules of all levels before
  /// it count, too. Empty for the first one.
  List<String> rulesOf(int level) {
    return [
      ?switch (level) {
        2 => 'Each opponent has upgraded 1 more card.',
        3 => 'You set out without gold.',
        4 => 'Elites and bosses have 1 more treasure.',
        5 => 'Everything at markets costs about a quarter more.',
        6 => 'Elites and bosses have 1 more ${base.words.life}.',
        8 => 'You set out with 1 life less.',
        9 => 'Each boss has a rare treasure on top of its others.',
        _ => null,
      },
      if (level > 1) ...{
        for (final opponent in content.opponents)
          if (opponent.level == level)
            '${switch (opponent.kind) {
              .fight => 'A new opponent',
              .elite => 'A new elite',
              .boss => 'A new boss',
            }} can turn up in ${switch (opponent.sea) {
              null => 'every sea',
              final sea => 'sea $sea',
            }}.',
      },
    ];
  }

  /// Lives at the start on [level].
  static int livesOn(int level) =>
      level < 8 ? maxVoyageLives : maxVoyageLives - 1;

  /// Sets out with one of [startLeaders] or, if the player has them, another of
  /// [leaders] or one of [customLeaders]. A survival run goes on beyond the last
  /// sea, until the last life is lost.
  VoyageRun start({
    required int seed,
    required String leaderId,
    int level = 1,
    bool isSurvival = false,
  }) => VoyageRun(
    seed: seed,
    leaderId: leaderId,
    level: level,
    isSurvival: isSurvival,
    deck: {
      for (final entry
          in content.starts[leaderId] ??
              _forge
                  .build(
                    name: 'Start',
                    leader: card(leaderId),
                    seed: simulationSeed(seed, 2),
                    size: voyageStartSize,
                    copies: 3,
                  )
                  .mainDeck)
        entry.cardId: entry.count,
    },
    lives: livesOn(level),
    gold: level < 3 ? 50 : 0,
  );

  /// [run] without what the cards of today no longer have, or `null` if it
  /// cannot go on with them.
  VoyageRun? repaired(VoyageRun run) {
    // Leaders are cards too, but never part of a deck.
    bool exists(String id) =>
        (isCustom(id) || base[id] != null) && card(id).type != .leader;
    final leader = _customCards[run.leaderId] ?? base[run.leaderId];
    if (leader?.type != .leader ||
        run.sea < 1 ||
        (run.sea > voyageSeas && !run.isSurvival) ||
        run.row >= VoyageMap.length ||
        (run.row >= 0 &&
            (run.column ?? 0) >= mapOf(run).rows[run.row].length)) {
      return null;
    }
    final stop = run.stop;
    final next = run.copyWith(
      deck: {
        for (final MapEntry(:key, :value) in run.deck.entries)
          if (exists(key)) key: value,
      },
      upgrades: {
        for (final MapEntry(:key, :value) in run.upgrades.entries)
          if (exists(key))
            key: [
              for (final id in value)
                if (_upgrade(key, id) != null) id,
            ],
      },
      treasures: [...run.treasures.where(_treasures.containsKey)],
      stop: switch (stop) {
        AtReward(:final gold, :final cards, :final treasures) => AtReward(
          gold: gold,
          cards: [...cards.where(exists)],
          treasures: [...treasures.where(_treasures.containsKey)],
        ),
        AtMarket(:final cards, :final treasures) => AtMarket(
          cards: [...cards.where(exists)],
          treasures: [...treasures.where(_treasures.containsKey)],
          hasUpgrade: stop.hasUpgrade,
          hasRemoval: stop.hasRemoval,
        ),
        BeforeFight() when fightKindOf(run) == null => const OnMap(),
        AfterEncounter(:final news, :final cards, :final treasures) =>
          AfterEncounter(
            news,
            lostUpgrades: stop.lostUpgrades,
            cards: [...cards.where(exists)],
            treasures: [...treasures.where(_treasures.containsKey)],
          ),
        AtEncounter(:final id)
            when !content.encounters.any((other) => other.id == id) =>
          const OnMap(),
        _ => stop,
      },
    );
    return next.deckSize < minVoyageDeckSize ? null : next;
  }

  // ---------------------------------------------------------------------------
  // On the way
  // ---------------------------------------------------------------------------

  /// Sails to the place at [column] of the next row.
  VoyageRun sail(VoyageRun run, int column) {
    final map = mapOf(run);
    final row = run.row + 1;
    if (run.stop is! OnMap ||
        row >= VoyageMap.length ||
        !map.nextFrom(row, run.column).contains(column)) {
      return run;
    }
    final there = run.movedTo(
      sea: run.sea,
      row: row,
      column: column,
      stop: const OnMap(),
    );
    final treasures = _treasureOffers(there, 2);
    return there.copyWith(
      stop: switch (map.rows[row][column]) {
        .fight || .elite || .boss => const BeforeFight(),
        .harbor => const AtHarbor(),
        .treasure => AtReward(
          gold: treasures.isEmpty ? goldForTreasure : 0,
          cards: const [],
          treasures: treasures,
        ),
        .market => AtMarket(
          cards: [..._cardOffers(there, 3), ..._customOffers(there, 1)],
          treasures: treasures,
        ),
        .encounter => AtEncounter(_encounterAt(there).id),
      },
      gold: map.rows[row][column] == .treasure && treasures.isEmpty
          ? there.gold + goldForTreasure
          : null,
    );
  }

  VoyageEncounter _encounterAt(VoyageRun run) {
    // In an order that holds for the whole voyage, so that nothing happens
    // twice in a sea if there is enough of it.
    final (order, _) = SeededRng(simulationSeed(run.seed, 4000))
        .shuffle(content.encounters);
    return order[((run.sea - 1) * VoyageMap.length + run.row) % order.length];
  }

  /// How the island where [run] is looks, or `null` if nobody has drawn it.
  PlacePicture? pictureAt(VoyageRun run) {
    final VoyageRun(:row, :column) = run;
    if (row < 0 || column == null) {
      return null;
    }
    final isEncounter = mapOf(run).rows[row][column] == .encounter;
    final place = isEncounter ? _encounterAt(run).place : null;
    return content.places[place] ?? content.places[islandsOf(run)[row][column]];
  }

  /// The sea where [run] is. A survival run sails through them again and again.
  VoyageSea seaOf(VoyageRun run) {
    final seas = content.seas;
    final index = (run.sea - 1) % max<int>(voyageSeas, seas.length);
    return seas[min(index, seas.length - 1)];
  }

  /// The names of the islands on the map of [run], by row and column.
  List<List<String>> islandsOf(VoyageRun run) {
    final rows = mapOf(run).rows;
    String? homeAt(int row, int column) =>
        switch (_fightKindAt(rows[row][column])) {
          null => null,
          final kind => _opponentFor(
            run.movedTo(
              sea: run.sea,
              row: row,
              column: column,
              stop: const OnMap(),
            ),
            kind,
          ).island,
        };
    // The same opponent can be at two places. They live at the first.
    final homes = <String, (int, int)>{};
    for (final (row, places) in rows.indexed) {
      for (var column = 0; column < places.length; column++) {
        if (homeAt(row, column) case final home?) {
          homes.putIfAbsent(home, () => (row, column));
        }
      }
    }
    // Stories come second: somebody who lives there matters more.
    for (final (row, places) in rows.indexed) {
      final column = places.indexOf(.encounter);
      if (column >= 0) {
        final place = _encounterAt(
          run.movedTo(
            sea: run.sea,
            row: row,
            column: column,
            stop: const OnMap(),
          ),
        ).place;
        if (place != null) {
          homes.putIfAbsent(place, () => (row, column));
        }
      }
    }
    final (shuffled, _) = SeededRng(simulationSeed(run.seed, 8000 + run.sea))
        .shuffle(seaOf(run).islands);
    final free = [
      ...{
        ...shuffled,
        // A pack may have fewer names than the map has islands.
        ...defaultSeas[(run.sea - 1) % defaultSeas.length].islands,
      }.where((name) => !homes.containsKey(name)),
    ];
    // The place of somebody or something that is not here comes last.
    final all = {
      for (final opponent in content.opponents) ?opponent.island,
      for (final encounter in content.encounters) ?encounter.place,
    };
    final own = {...shuffled};
    final names = [
      ...free.where((name) => own.contains(name) && !all.contains(name)),
      ...free.where((name) => own.contains(name) && all.contains(name)),
      ...free.where((name) => !own.contains(name)),
    ].iterator;
    final byPlace = {
      for (final MapEntry(:key, :value) in homes.entries) value: key,
    };
    return [
      for (final (row, places) in rows.indexed)
        [
          for (var column = 0; column < places.length; column++)
            byPlace[(row, column)] ?? (names..moveNext()).current,
        ],
    ];
  }

  /// Goes on from anywhere where nothing has to be decided.
  VoyageRun leave(VoyageRun run) => switch (run.stop) {
    AtReward() || AtMarket() || AtHarbor() || AfterEncounter() => _onward(run),
    _ => run,
  };

  VoyageRun _onward(VoyageRun run) => run.row < VoyageMap.length - 1
      ? run.copyWith(stop: const OnMap())
      : run.movedTo(
          sea: run.sea + 1,
          row: -1,
          column: null,
          stop: const OnMap(),
        );

  /// Ends the voyage early.
  VoyageRun giveUp(VoyageRun run) => run.stop is VoyageOver
      ? run
      : run.copyWith(stop: const VoyageOver(hasWon: false));

  // ---------------------------------------------------------------------------
  // Rewards, markets, harbors, encounters
  // ---------------------------------------------------------------------------

  /// Takes the card with [id] from the reward.
  VoyageRun takeCard(VoyageRun run, String id) => switch (run.stop) {
    AtReward(:final gold, :final cards, :final treasures)
        when cards.contains(id) =>
      _withCard(run, id).copyWith(
        stop: AtReward(gold: gold, cards: const [], treasures: treasures),
      ),
    _ => run,
  };

  /// Takes the treasure with [id] from the reward.
  VoyageRun takeTreasure(VoyageRun run, String id) => switch (run.stop) {
    AtReward(:final gold, :final cards, :final treasures)
        when treasures.contains(id) =>
      _withTreasure(run, id).copyWith(
        stop: AtReward(gold: gold, cards: cards, treasures: const []),
      ),
    _ => run,
  };

  /// Buys the card with [id].
  VoyageRun buyCard(VoyageRun run, String id) {
    final stop = run.stop;
    if (stop is! AtMarket ||
        !stop.cards.contains(id) ||
        run.gold < priceOf(run, id)) {
      return run;
    }
    return _withCard(run, id).copyWith(
      gold: run.gold - priceOf(run, id),
      stop: AtMarket(
        cards: [...stop.cards.where((other) => other != id)],
        treasures: stop.treasures,
        hasUpgrade: stop.hasUpgrade,
        hasRemoval: stop.hasRemoval,
      ),
    );
  }

  /// Buys the treasure with [id].
  VoyageRun buyTreasure(VoyageRun run, String id) {
    final stop = run.stop;
    if (stop is! AtMarket ||
        !stop.treasures.contains(id) ||
        run.gold < priceIn(run, VoyagePrices.treasure)) {
      return run;
    }
    final next = _withTreasure(run, id);
    return next.copyWith(
      gold: next.gold - priceIn(run, VoyagePrices.treasure),
      stop: AtMarket(
        cards: stop.cards,
        treasures: [...stop.treasures.where((other) => other != id)],
        hasUpgrade: stop.hasUpgrade,
        hasRemoval: stop.hasRemoval,
      ),
    );
  }

  /// Gives the card with [cardId] one of [upgradesFor] it, at a harbor or for
  /// gold at a market.
  VoyageRun upgradeCard(VoyageRun run, String cardId, String upgradeId) {
    if (!upgradesFor(run, cardId).any((upgrade) => upgrade.id == upgradeId)) {
      return run;
    }
    return _serve(
      run,
      price: priceIn(run, VoyagePrices.upgrade),
      isSold: (market) => !market.hasUpgrade,
      sell: (market) => AtMarket(
        cards: market.cards,
        treasures: market.treasures,
        hasUpgrade: false,
        hasRemoval: market.hasRemoval,
      ),
      change: (run) => _withUpgrade(run, cardId, upgradeId),
    );
  }

  /// Takes the card with [cardId] out of the deck, at a harbor or for gold at a
  /// market.
  VoyageRun removeCard(VoyageRun run, String cardId) => !canRemove(run, cardId)
      ? run
      : _serve(
          run,
          price: priceIn(run, VoyagePrices.removal),
          isSold: (market) => !market.hasRemoval,
          sell: (market) => AtMarket(
            cards: market.cards,
            treasures: market.treasures,
            hasUpgrade: market.hasUpgrade,
            hasRemoval: false,
          ),
          change: (run) => _without(run, cardId),
        );

  VoyageRun _serve(
    VoyageRun run, {
    required int price,
    required bool Function(AtMarket market) isSold,
    required AtMarket Function(AtMarket market) sell,
    required VoyageRun Function(VoyageRun run) change,
  }) => switch (run.stop) {
    AtHarbor() => _onward(change(run)),
    final AtMarket market when !isSold(market) && run.gold >= price => change(
      run,
    ).copyWith(gold: run.gold - price, stop: sell(market)),
    _ => run,
  };

  /// Wins back a life at a harbor.
  VoyageRun rest(VoyageRun run) =>
      run.stop is! AtHarbor || run.lives >= maxVoyageLives
      ? run
      : _onward(run.copyWith(lives: run.lives + 1));

  /// Chooses way out number [index] of an encounter.
  VoyageRun choose(VoyageRun run, int index) {
    final stop = run.stop;
    if (stop is! AtEncounter) {
      return run;
    }
    final choices = encounter(stop.id).choices;
    if (index < 0 ||
        index >= choices.length ||
        !canChoose(run, choices[index])) {
      return run;
    }
    var choice = choices[index];
    final news = <String>[];
    if (choice.otherwise case final otherwise?) {
      final (roll, _) = _rng(run, 13).nextInt(100);
      final isLucky = roll < choice.chance;
      news.add(isLucky ? 'You are lucky!' : 'No luck this time.');
      choice = isLucky ? choice : otherwise;
    }
    final cards = <String>{};
    final lostUpgrades = <String, List<String>>{};
    var next = run;
    if (choice.gold != 0) {
      next = next.copyWith(gold: next.gold + choice.gold);
      news.add(
        choice.gold > 0
            ? 'You get ${choice.gold} gold.'
            : 'You pay ${-choice.gold} gold.',
      );
    }
    if (choice.lives != 0) {
      final lives = min(maxVoyageLives, next.lives + choice.lives);
      final change = lives - next.lives;
      next = next.copyWith(lives: lives);
      news.add(switch (change) {
        0 => 'You already have all your lives.',
        > 0 => 'You win back $change ${change == 1 ? 'life' : 'lives'}.',
        _ => 'You lose ${-change} ${change == -1 ? 'life' : 'lives'}.',
      });
    }
    // Losses first, so that nobody loses what they have just got.
    for (final id in _pick(
      [
        for (final id in next.deck.keys)
          if (canRemove(next, id)) id,
      ],
      choice.lostCards,
      _rng(run, 11),
    )) {
      if (canRemove(next, id)) {
        news.add('${cardIn(next, id).nameWithId} leaves your deck.');
        if (next.upgrades[id] case final upgrades?) {
          lostUpgrades[id] = upgrades;
        }
        next = _without(next, id);
      }
    }
    final treasures = _treasureOffers(next, choice.treasures);
    for (final id in treasures) {
      next = _withTreasure(next, id);
    }
    for (final id in [
      ..._customOffers(next, choice.customCards),
      ..._cardOffers(next, choice.cards),
    ]) {
      next = _withCard(next, id);
      cards.add(id);
      news.add(
        '$copiesPerOffer copies of ${card(id).nameWithId} join your deck.',
      );
    }
    for (final id in _pick(
      [
        for (final id in next.deck.keys)
          if (upgradesFor(next, id).isNotEmpty) id,
      ],
      choice.upgrades,
      _rng(run, 12),
    )) {
      final upgrade = upgradesFor(next, id).first;
      next = _withUpgrade(next, id, upgrade.id);
      cards.add(id);
      news.add('${card(id).nameWithId} becomes better. ${upgrade.text}');
    }
    return news.isEmpty && treasures.isEmpty
        ? _onward(next)
        : next.copyWith(
            stop: AfterEncounter(
              List.unmodifiable(news),
              cards: List.unmodifiable(cards),
              treasures: List.unmodifiable(treasures),
              lostUpgrades: Map.unmodifiable(lostUpgrades),
            ),
          );
  }

  /// The card that [line] of the [AfterEncounter.news] of [run] names: as it is
  /// now, or as it was when it left the deck.
  ///
  /// Kept voyages have no more than the sentence, so its number is what counts.
  CardDefinition? cardInNews(VoyageRun run, String line) {
    for (final match in _cardNumber.allMatches(line)) {
      final id = match[1]!;
      // With upgrades, more follows the name.
      if (!(isCustom(id) || base[id] != null) ||
          !line.substring(0, match.start).contains(card(id).name)) {
        continue;
      }
      final now = cardIn(run, id);
      final lost = switch (run.stop) {
        AfterEncounter(:final lostUpgrades) => lostUpgrades[id],
        _ => null,
      };
      if (lost == null) {
        return now;
      }
      final before = cardIn(
        run.copyWith(upgrades: {...run.upgrades, id: lost}),
        id,
      );
      // The same card can have joined the deck again, as it is printed.
      return !run.deck.containsKey(id) || line.contains(before.nameWithId)
          ? before
          : now;
    }
    return null;
  }

  static final _cardNumber = RegExp(r'\(([^()\s]+)\)');

  VoyageRun _withCard(VoyageRun run, String id) => run.copyWith(
    deck: {...run.deck, id: (run.deck[id] ?? 0) + copiesPerOffer},
    joined: run.wins == 0 ? null : {...run.joined, id: run.wins},
  );

  VoyageRun _without(VoyageRun run, String id) => run.copyWith(
    deck: {...run.deck}..remove(id),
    joined: {...run.joined}..remove(id),
    upgrades: {...run.upgrades}..remove(id),
  );

  VoyageRun _withUpgrade(VoyageRun run, String cardId, String upgradeId) =>
      run.copyWith(
        upgrades: {
          ...run.upgrades,
          cardId: [...?run.upgrades[cardId], upgradeId],
        },
      );

  VoyageRun _withTreasure(VoyageRun run, String id) {
    final found = treasure(id);
    return run.copyWith(
      treasures: [...run.treasures, id],
      gold: run.gold + found.gold,
      lives: min(maxVoyageLives, run.lives + found.lives),
    );
  }

  List<String> _cardOffers(VoyageRun run, int count) => [
    for (final card in _forge.offers(
      leader: card(run.leaderId),
      seed: _rng(run, 4).state,
      count: count,
    ))
      card.id,
  ];

  List<String> _customOffers(VoyageRun run, int count) => [
    for (final card in _customForge.offers(
      leader: card(run.leaderId),
      seed: _rng(run, 5).state,
      count: count,
    ))
      card.id,
  ];

  List<String> _treasureOffers(VoyageRun run, int count, {bool rare = false}) =>
      _pick(
        [
          for (final treasure in content.treasures)
            if (treasure.isRare == rare && !run.treasures.contains(treasure.id))
              treasure.id,
        ],
        count,
        _rng(run, rare ? 6 : 7),
      );

  // ---------------------------------------------------------------------------
  // Fights
  // ---------------------------------------------------------------------------

  /// What kind of fight waits where [run] is, or `null` if none does.
  FightKind? fightKindOf(VoyageRun run) {
    final column = run.column;
    if (column == null || run.stop is! BeforeFight) {
      return null;
    }
    return _fightKindAt(mapOf(run).rows[run.row][column]);
  }

  static FightKind? _fightKindAt(VoyagePlace place) => switch (place) {
    .fight => .fight,
    .elite => .elite,
    .boss => .boss,
    .encounter || .market || .harbor || .treasure => null,
  };

  /// The fight that waits where [run] is, or `null` if none does.
  VoyageFight? fight(VoyageRun run) {
    final kind = fightKindOf(run);
    if (kind == null) {
      return null;
    }
    final lost = (run.stop as BeforeFight).lost;
    final strength = _strengthOf(
      kind,
      run,
    ).after(max(0, run.sea - voyageSeas)).on(run.level, kind);
    final opponent = _opponentFor(run, kind);
    final leader = card(opponent.leaderId);

    // As in the player's deck, all copies of a card have the same upgrades.
    var cards =
        opponent.deck ??
        _forge
            .build(
              name: opponent.name,
              leader: leader,
              seed: _rng(run, 21).state,
              strength: strength.deck,
            )
            .mainDeck;
    final custom = [
      for (final card in _customForge.offers(
        leader: leader,
        seed: _rng(run, 22).state,
        count: strength.customCards,
        except: {for (final entry in cards) entry.cardId},
      ))
        card.id,
    ];
    final (replaced, _) = _rng(run, 23).shuffle([
      for (var i = 0; i < cards.length; i++)
        if (!isCustom(cards[i].cardId)) i,
    ]);
    cards = [...cards];
    for (final (index, id) in custom.indexed) {
      if (index < replaced.length) {
        final at = replaced[index];
        cards[at] = DeckEntry(cardId: id, count: cards[at].count);
      }
    }
    final treasures = [
      for (final id in opponent.treasures) treasure(id),
      ..._pick(
        [
          for (final treasure in content.treasures)
            if (treasure.helpsInFights &&
                !treasure.isRare &&
                !opponent.treasures.contains(treasure.id))
              treasure,
        ],
        strength.treasures,
        _rng(run, 24),
      ),
      if (run.level >= 9 && kind == .boss)
        ..._pick(
          [
            for (final treasure in content.treasures)
              if (treasure.helpsInFights &&
                  treasure.isRare &&
                  !opponent.treasures.contains(treasure.id))
                treasure,
          ],
          1,
          _rng(run, 26),
        ),
    ];
    final upgraded = {
      for (final entry in _pick(cards, strength.upgrades, _rng(run, 25)))
        entry.cardId,
    };

    final made = <String, CardDefinition>{};
    final sources = <String, String>{};
    String add(CardDefinition card, String printedId) {
      if (base[card.id] == null) {
        made[card.id] = card;
        sources[card.id] = printedId;
      }
      return card.id;
    }

    final playerLeader = leaderIn(run);
    final opponentLeader = _leaderWith(
      leader,
      treasures,
      life: strength.life,
      power: strength.power,
    );
    final playerDeck = DeckList(
      name: 'Voyage',
      leaderId: add(playerLeader, run.leaderId),
      mainDeck: [
        for (final MapEntry(:key, :value) in run.deck.entries)
          DeckEntry(
            cardId: add(cardIn(run, key), key),
            count: value,
            joined: run.joined[key],
          ),
      ],
    );
    final opponentDeck = DeckList(
      name: opponent.name,
      leaderId: add(opponentLeader, leader.id),
      mainDeck: [
        for (final (index, entry) in cards.indexed)
          DeckEntry(
            cardId: add(
              _opponentCard(
                entry.cardId,
                treasures,
                isUpgraded: upgraded.contains(entry.cardId),
                power: strength.power,
                rng: _rng(run, 100 + index),
              ),
              entry.cardId,
            ),
            count: entry.count,
          ),
      ],
    );
    final own = [...run.treasures.map(treasure)];
    return VoyageFight(
      id: fightIdOf(run)!,
      opponent: opponent,
      catalog: _catalogWith(
        made,
        sources,
        rules: base.rules.withMoreEnergy(moreEnergyEachTurnIn(run.sea)),
      ),
      playerDeck: playerDeck,
      opponentDeck: opponentDeck,
      terms: MatchTerms(
        freeDecks: true,
        p1: _headStart(run, own, playerDeck, playerLeader),
        p2: _headStart(run, treasures, opponentDeck, opponentLeader),
      ),
      difficulty: .planning,
      seed: _rng(run, 200 + lost).state,
      playerTreasures: [...own.where((treasure) => treasure.helpsInFights)],
      opponentTreasures: treasures,
      opponentUpgrades: upgraded.length,
      opponentPower: strength.power,
    );
  }

  /// The ID of the fight that waits where [run] is, or `null` if none does.
  String? fightIdOf(VoyageRun run) => switch (run.stop) {
    BeforeFight(:final lost) when fightKindOf(run) != null =>
      // Another number with other rules of fights: a match that was kept in the
      // middle cannot go on with them, and starts again.
      'voyage3_${run.seed}_${run.sea}_${run.row}_${run.column}_$lost',
    _ => null,
  };

  /// The run after the fight with [fightId]. [lifeLeft] are the Life cards that
  /// the player still had. A fight that was counted already changes nothing.
  VoyageRun finishFight(
    VoyageRun run, {
    required String fightId,
    required bool hasWon,
    int lifeLeft = 0,
  }) {
    final kind = fightKindOf(run);
    if (kind == null || fightId != fightIdOf(run)) {
      return run;
    }
    if (!hasWon) {
      final lives = run.lives - 1;
      return run.copyWith(
        lives: lives,
        stop: lives <= 0
            ? const VoyageOver(hasWon: false)
            : BeforeFight(lost: (run.stop as BeforeFight).lost + 1),
      );
    }
    final own = [...run.treasures.map(treasure)];
    final gold =
        switch (kind) {
          .fight => 20,
          .elite => 35,
          .boss => 60,
        } +
        3 * lifeLeft +
        own.fold<int>(0, (sum, treasure) => sum + treasure.goldPerFight);
    final next = run.copyWith(
      wins: run.wins + 1,
      gold: run.gold + gold,
      beaten: _opponentFor(run, kind).leaderId,
    );
    if (kind == .boss && run.sea >= voyageSeas && !run.isSurvival) {
      return next.copyWith(stop: const VoyageOver(hasWon: true));
    }
    final count =
        3 + own.fold<int>(0, (sum, treasure) => sum + treasure.extraOffers);
    // The further the voyage, the more often a card from outside turns up.
    final (roll, _) = _rng(run, 8).nextInt(100);
    final custom = _customOffers(run, switch (kind) {
      .fight => roll < 15 * run.sea ? 1 : 0,
      .elite => 1,
      .boss => 3,
    });
    return next.copyWith(
      stop: AtReward(
        gold: gold,
        cards: [...custom, ..._cardOffers(run, max(0, count - custom.length))],
        treasures: switch (kind) {
          .fight => const [],
          .elite => _treasureOffers(run, 2),
          .boss => _treasureOffers(run, 3, rare: true),
        },
      ),
    );
  }

  /// The Leader whom the player has just beaten in [run] and can set out with
  /// from now on, or `null` if there is none: most can be chosen anyway.
  CardDefinition? unlockedIn(VoyageRun run) {
    final hasBeaten = switch (run.stop) {
      AtReward() => true,
      VoyageOver(:final hasWon) => hasWon,
      _ => false,
    };
    return hasBeaten ? customLeaders({?run.beaten}).firstOrNull : null;
  }

  /// [progress] with what [run] adds to it. The same run adds nothing twice.
  VoyageProgress progressWith(VoyageProgress progress, VoyageRun run) =>
      progress.joined(
        VoyageProgress(
          won: hasCrossed(run) ? min(run.level, maxVoyageLevel) : 0,
          leaders: {?unlockedIn(run)?.id},
          survived: {if (run.isSurvival && run.wins > 0) run.level: run.wins},
        ),
      );

  /// Whether the player has beaten the boss of the last sea of a voyage in
  /// [run], with which a survival run goes on.
  bool hasCrossed(VoyageRun run) => switch (run.stop) {
    VoyageOver(hasWon: true) => true,
    AtReward() when run.row == VoyageMap.length - 1 => run.sea >= voyageSeas,
    _ => run.sea > voyageSeas,
  };

  VoyageOpponent _opponentFor(VoyageRun run, FightKind kind) {
    final fitting = [
      for (final opponent in content.opponents)
        if (opponent.kind == kind &&
            switch (opponent.sea) {
              null => true,
              // Beyond the last sea, everybody but the weakest comes back.
              final sea when run.sea > voyageSeas => sea > 1,
              final sea => sea == run.sea,
            } &&
            opponent.level <= run.level &&
            // Without a deck of its own, there have to be cards for one.
            (opponent.deck != null ||
                _forge.cardsFor(card(opponent.leaderId)).isNotEmpty))
          opponent,
    ];
    if (fitting.isNotEmpty) {
      // In an order that holds for the whole sea, so that nobody comes twice if
      // there are enough of them.
      final (order, _) = SeededRng(
        simulationSeed(run.seed, 5000 + run.sea * 10 + kind.index),
      ).shuffle(fitting);
      return order[run.row % order.length];
    }
    final leader = _pick(leaders, 1, _rng(run, 20)).single;
    return VoyageOpponent(
      id: leader.id.toLowerCase(),
      name: leader.name,
      leaderId: leader.id,
      kind: kind,
    );
  }

  CardDefinition _opponentCard(
    String id,
    List<Treasure> treasures, {
    required bool isUpgraded,
    required int power,
    required SeededRng rng,
  }) {
    final printed = card(id);
    final options = [
      ...?content.upgrades[id],
      ..._standardUpgradesFor(printed),
    ];
    return upgradedCard(printed, [
      if (isUpgraded && options.isNotEmpty)
        options[rng.nextInt(options.length).$1],
      ..._fromTreasures(printed, treasures),
      ?_morePower(printed, power),
    ]);
  }

  /// How much more Energy than in a normal match both players can have in [sea].
  static int moreEnergyIn(int sea) => switch (sea) {
    1 => 2,
    2 => 6,
    _ => 10,
  };

  /// How much more of it each turn brings in [sea], so that it is not only for
  /// the longest fights.
  static int moreEnergyEachTurnIn(int sea) => min(sea, voyageSeas) - 1;

  /// What [treasures] give before the first turn to somebody with [deck] and
  /// [leader].
  SeatTerms _headStart(
    VoyageRun run,
    List<Treasure> treasures,
    DeckList deck,
    CardDefinition leader,
  ) {
    final room = deck.mainDeckCount - 1 - base.rules.dealt(leader.life!);
    final moreEnergy = treasures.fold(
      moreEnergyIn(run.sea),
      (sum, treasure) => sum + treasure.moreEnergy,
    );
    return SeatTerms(
      moreEnergy: moreEnergy,
      extraCards: treasures
          .fold(0, (sum, treasure) => sum + treasure.extraCards)
          .clamp(0, max(0, min(5, room))),
      extraEnergy: min(
        base.energyOf(leader) + moreEnergy,
        treasures.fold(0, (sum, treasure) => sum + treasure.extraEnergy),
      ),
    );
  }

  static _Strength _strengthOf(FightKind kind, VoyageRun run) =>
      switch ((run.sea, kind)) {
        (1, .fight) => _Strength(deck: 0.4, life: run.row == 0 ? -2 : -1),
        (1, .elite) => const _Strength(deck: 0.6, life: -1),
        (1, .boss) => const _Strength(deck: 0.7, upgrades: 3),
        (2, .fight) => const _Strength(
          deck: 0.8,
          upgrades: 5,
          treasures: 1,
          customCards: 1,
        ),
        (2, .elite) => const _Strength(
          deck: 0.8,
          upgrades: 6,
          treasures: 2,
          customCards: 2,
        ),
        (2, .boss) => const _Strength(
          deck: 0.9,
          upgrades: 6,
          treasures: 1,
          customCards: 1,
        ),
        (_, .fight) => const _Strength(
          deck: 0.9,
          life: 1,
          upgrades: 9,
          treasures: 2,
          customCards: 2,
        ),
        (_, .elite) => const _Strength(
          deck: 1,
          life: 1,
          upgrades: 11,
          treasures: 3,
          customCards: 4,
        ),
        (_, .boss) => const _Strength(
          deck: 1,
          life: 1,
          upgrades: 12,
          treasures: 2,
          customCards: 4,
        ),
      };

  /// [base] and [made], where each card has the pictures of the pack that its
  /// original is from.
  CardCatalog _catalogWith(
    Map<String, CardDefinition> made,
    Map<String, String> sources, {
    required GameRules rules,
  }) {
    final voyagePack = base.packs
        .where((pack) => identical(pack.voyage?.cards, content.cards))
        .firstOrNull;
    final byPack = <CardPackManifest, List<CardDefinition>>{};
    for (final card in made.values) {
      final id = base.packIdFor(sources[card.id]!);
      final pack =
          base.packs.where((pack) => pack.packId == id).firstOrNull ??
          voyagePack ??
          base.packs.first;
      byPack.putIfAbsent(pack, () => []).add(card);
    }
    return CardCatalog.merge(
      [
        ...base.packs,
        for (final MapEntry(key: pack, value: cards) in byPack.entries)
          CardPackManifest(
            packId: '${pack.packId}-voyage',
            name: pack.name,
            version: pack.version,
            imageBaseUrl: pack.imageBaseUrl,
            cards: cards,
          ),
      ],
      resourceLabel: base.manifest.resourceLabel,
      rules: rules,
    );
  }

  // ---------------------------------------------------------------------------
  // Chance
  // ---------------------------------------------------------------------------

  /// A generator for one [purpose] at the place where [run] is.
  static SeededRng _rng(VoyageRun run, int purpose) => SeededRng(
    simulationSeed(
      run.seed,
      ((run.sea * 100 + run.row + 1) * 10 + (run.column ?? 0)) * 1000 + purpose,
    ),
  );

  static List<T> _pick<T>(List<T> from, int count, SeededRng rng) =>
      rng.shuffle(from).$1.take(count).toList();
}

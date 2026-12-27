import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/src/voyage/default_voyage.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final voyage = VoyageEngine(catalog);

  VoyageRun start([int seed = 1]) =>
      voyage.start(seed: seed, leaderId: voyage.startLeaders(seed).first.id);

  VoyageRun reopened(VoyageRun run) => VoyageRun.fromJson(
    jsonDecode(jsonEncode(run.toJson())) as Map<String, Object?>,
  );

  VoyageRun finish(VoyageRun run, {required bool hasWon, int lifeLeft = 0}) =>
      voyage.finishFight(
        run,
        fightId: voyage.fightIdOf(run) ?? '',
        hasWon: hasWon,
        lifeLeft: lifeLeft,
      );

  /// Every step that a player could take from [run].
  List<VoyageRun Function()> stepsFrom(VoyageRun run) => switch (run.stop) {
    OnMap() => [
      for (final column in voyage.mapOf(run).nextFrom(run.row + 1, run.column))
        () => voyage.sail(run, column),
    ],
    BeforeFight() => [
      // Four of five, so that some get to the end.
      for (var i = 0; i < 4; i++) () => finish(run, hasWon: true, lifeLeft: i),
      () => finish(run, hasWon: false),
    ],
    AtReward(:final cards, :final treasures) => [
      for (final id in cards) () => voyage.takeCard(run, id),
      for (final id in treasures) () => voyage.takeTreasure(run, id),
      if (cards.isEmpty && treasures.isEmpty) () => voyage.leave(run),
    ],
    AtMarket(:final cards, :final treasures) => [
      for (final id in cards)
        if (run.gold >= voyage.priceOf(id)) () => voyage.buyCard(run, id),
      for (final id in treasures)
        if (run.gold >= VoyagePrices.treasure)
          () => voyage.buyTreasure(run, id),
      () => voyage.leave(run),
    ],
    AtHarbor() => [
      if (run.lives < maxVoyageLives) () => voyage.rest(run),
      for (final id in run.deck.keys) ...[
        for (final upgrade in voyage.upgradesFor(run, id))
          () => voyage.upgradeCard(run, id, upgrade.id),
        if (voyage.canRemove(run, id)) () => voyage.removeCard(run, id),
      ],
    ],
    AtEncounter(:final id) => [
      for (final (index, choice) in voyage.encounter(id).choices.indexed)
        if (voyage.canChoose(run, choice)) () => voyage.choose(run, index),
    ],
    AfterEncounter() => [() => voyage.leave(run)],
    VoyageOver() => const [],
  };

  test('whatever a player does, a voyage goes on until it is over', () {
    final places = <VoyagePlace>{};
    var won = 0;
    for (var seed = 1; seed <= 150; seed++) {
      var rng = SeededRng(simulationSeed(3, seed));
      var run = start(seed);
      for (var step = 0; run.stop is! VoyageOver; step++) {
        expect(step, lessThan(400));
        final steps = stepsFrom(run);
        expect(steps, isNotEmpty, reason: '${run.toJson()}');
        final (choice, next) = rng.nextInt(steps.length);
        rng = next;
        final after = steps[choice]();
        expect(after, isNot(same(run)), reason: '${run.toJson()}');
        expect(reopened(after).toJson(), after.toJson());
        expect(voyage.repaired(after)?.toJson(), after.toJson());
        expect(after.gold, greaterThanOrEqualTo(0));
        expect(after.lives, inInclusiveRange(0, maxVoyageLives));
        expect(after.deckSize, greaterThanOrEqualTo(minVoyageDeckSize));
        expect(after.treasures.toSet(), hasLength(after.treasures.length));
        run = after;
        if (run.stop is! OnMap && run.stop is! VoyageOver) {
          places.add(voyage.mapOf(run).rows[run.row][run.column!]);
        }
        // Each fight can really be played.
        if (voyage.fight(run) case final fight?) {
          final match = GameEngine(fight.catalog).createMatch(
            matchId: fight.id,
            p1Deck: fight.playerDeck,
            p2Deck: fight.opponentDeck,
            seed: fight.seed,
            terms: fight.terms,
          );
          expect(match, isA<EngineOk<GameState>>(), reason: fight.id);
          expect(fight.playerDeck.mainDeckCount, run.deckSize);
        }
      }
      if ((run.stop as VoyageOver).hasWon) {
        won++;
        expect(run.wins, greaterThanOrEqualTo(6));
      } else {
        expect(run.lives, 0);
      }
    }
    expect(places, VoyagePlace.values.toSet());
    expect(won, greaterThan(5));
  });

  test('starts with one of three Leaders and a small deck', () {
    final leaders = voyage.startLeaders(8);
    expect({for (final leader in leaders) leader.id}, hasLength(3));
    final run = start(8);
    expect(run.deckSize, voyageStartSize);
    expect(run.deck.values, everyElement(3));
    expect(run.deck.keys.any(voyage.isCustom), isFalse);
    expect(run.toJson(), start(8).toJson());
    expect(run.toJson(), isNot(start(9).toJson()));
  });

  test('every place of the map can be reached and leads on', () {
    for (var seed = 1; seed <= 200; seed++) {
      final map = VoyageMap.of(seed: seed, sea: 1 + seed % 3);
      expect(map.rows, hasLength(VoyageMap.length));
      expect(map.rows.last, [VoyagePlace.boss]);
      for (var row = 1; row < map.rows.length; row++) {
        final reached = <int>{};
        for (var from = 0; from < map.rows[row - 1].length; from++) {
          final next = map.nextFrom(row, from);
          expect(next, isNotEmpty);
          reached.addAll(next);
        }
        expect(reached, hasLength(map.rows[row].length));
      }
    }
  });

  /// The first run at a [stop] that looks like T, playing on from seed to seed.
  (VoyageRun, T) at<T extends VoyageStop>([
    bool Function(VoyageRun run)? fits,
  ]) {
    for (var seed = 1; seed < 400; seed++) {
      var run = start(seed);
      while (run.stop is! VoyageOver) {
        final stop = run.stop;
        if (stop is T && (fits?.call(run) ?? true)) {
          return (run, stop);
        }
        run = stop is BeforeFight
            ? finish(run, hasWon: true)
            : stepsFrom(run).last();
      }
    }
    throw StateError('Never at $T');
  }

  test('a place that is out of reach stays out of reach', () {
    final run = start();
    expect(voyage.sail(run, 7), same(run));
    final there = voyage.sail(run, 0);
    expect(there.stop, isA<BeforeFight>());
    expect(voyage.sail(there, 0), same(there));
    expect(voyage.leave(there), same(there));
  });

  test('losing costs a life and gives another try with other cards', () {
    final first = voyage.sail(start(), 0);
    final again = finish(first, hasWon: false);
    expect(again.lives, maxVoyageLives - 1);
    final (a, b) = (voyage.fight(first)!, voyage.fight(again)!);
    // The same loss once more, as when an answer comes twice.
    expect(
      voyage.finishFight(again, fightId: a.id, hasWon: false),
      same(again),
    );
    expect(b.id, isNot(a.id));
    expect(b.seed, isNot(a.seed));
    expect(b.opponentDeck.toJson(), a.opponentDeck.toJson());

    var run = again;
    run = finish(run, hasWon: false);
    run = finish(run, hasWon: false);
    expect(run.stop, isA<VoyageOver>());
    expect((run.stop as VoyageOver).hasWon, isFalse);
    expect(finish(run, hasWon: true), same(run));
  });

  test('a win gives gold, more for Life that is left, and one card', () {
    final fight = voyage.sail(start(), 0);
    final close = finish(fight, hasWon: true);
    final easy = finish(fight, hasWon: true, lifeLeft: 4);
    expect(close.gold - fight.gold, 20);
    expect(easy.gold - fight.gold, 32);
    expect((easy.stop as AtReward).gold, 32);

    final cards = (close.stop as AtReward).cards;
    expect(cards.toSet(), hasLength(3));
    final taken = voyage.takeCard(close, cards.first);
    expect(taken.deckSize, close.deckSize + copiesPerOffer);
    // A second tap, or a second card.
    expect(voyage.takeCard(taken, cards.first), same(taken));
    expect(voyage.takeCard(taken, cards.last), same(taken));
    expect(voyage.leave(taken).stop, isA<OnMap>());
  });

  test('nothing at a market is sold twice or on credit', () {
    final (run, market) = at<AtMarket>();
    final poor = run.copyWith(gold: 10);
    final rich = run.copyWith(gold: 1000);
    final cardId = market.cards.first;
    expect(voyage.buyCard(poor, cardId), same(poor));
    final bought = voyage.buyCard(rich, cardId);
    expect(bought.gold, 1000 - voyage.priceOf(cardId));
    expect(voyage.buyCard(bought, cardId), same(bought));

    final treasureId = market.treasures.first;
    expect(voyage.buyTreasure(poor, treasureId), same(poor));
    final richer = voyage.buyTreasure(rich, treasureId);
    expect(richer.treasures, contains(treasureId));
    expect(voyage.buyTreasure(richer, treasureId), same(richer));

    final id = run.deck.keys.first;
    String upgrade(VoyageRun run) => voyage.upgradesFor(run, id).first.id;
    expect(voyage.upgradeCard(poor, id, upgrade(poor)), same(poor));
    final upgraded = voyage.upgradeCard(rich, id, upgrade(rich));
    expect(upgraded.gold, 1000 - VoyagePrices.upgrade);
    expect(voyage.upgradeCard(upgraded, id, upgrade(upgraded)), same(upgraded));
    final smaller = voyage.removeCard(upgraded, id);
    expect(smaller.deck, isNot(contains(id)));
    expect(smaller.upgrades, isNot(contains(id)));
    expect(voyage.removeCard(smaller, run.deck.keys.last), same(smaller));
  });

  test('a harbor gives one thing', () {
    final (run, _) = at<AtHarbor>();
    expect(voyage.rest(run.copyWith(lives: 3)).stop, isA<AtHarbor>());
    final rested = voyage.rest(run.copyWith(lives: 1));
    expect(rested.lives, 2);
    expect(rested.stop, isA<OnMap>());
    final id = run.deck.keys.first;
    final upgraded = voyage.upgradeCard(
      run,
      id,
      voyage.upgradesFor(run, id).last.id,
    );
    expect(upgraded.gold, run.gold);
    expect(upgraded.stop, isA<OnMap>());
    expect(voyage.leave(run).stop, isA<OnMap>());
  });

  test('upgrades count for all copies, up to three, and are not rerolled', () {
    final (run, _) = at<AtHarbor>();
    final id = run.deck.keys.first;
    final offers = voyage.upgradesFor(run, id);
    expect({for (final upgrade in offers) upgrade.id}, hasLength(3));
    expect(
      [for (final upgrade in voyage.upgradesFor(reopened(run), id)) upgrade.id],
      [for (final upgrade in offers) upgrade.id],
    );
    expect(voyage.upgradeCard(run, id, 'nonsense'), same(run));

    final full = run.copyWith(
      upgrades: {
        id: ['cost', 'draw', 'draw'],
      },
    );
    expect(voyage.upgradesFor(full, id), isEmpty);
    expect(voyage.cardIn(full, id).name, endsWith('+3'));
  });

  test('a boss leaves rare treasures and opens the next sea', () {
    final (run, reward) = at<AtReward>(
      (run) => run.row == VoyageMap.length - 1,
    );
    expect(reward.treasures, hasLength(3));
    expect(reward.treasures.every((id) => voyage.treasure(id).isRare), isTrue);
    expect(reward.cards.where(voyage.isCustom), hasLength(2));
    final next = voyage.leave(run);
    expect((next.sea, next.row, next.column), (run.sea + 1, -1, null));
  });

  test('treasures reach the fight', () {
    final run = voyage
        .sail(voyage.start(seed: 1, leaderId: 'EX01-001'), 0)
        .copyWith(
          treasures: ['compass', 'storm-engine', 'heart', 'figurehead'],
        );
    final fight = voyage.fight(run)!;
    expect(
      fight.terms.p1,
      const SeatTerms(extraCards: 1, extraEnergy: 2, moreEnergy: 2),
    );
    final leader = fight.catalog.require(fight.playerDeck.leaderId);
    expect(leader.life, catalog.require('EX01-001').life! + 2);
    for (final (index, id) in run.deck.keys.indexed) {
      final now = fight.catalog.require(
        fight.playerDeck.mainDeck[index].cardId,
      );
      final printed = voyage.card(id);
      expect(now.power, switch (printed.power) {
        null => null,
        final power => power + 1000,
      });
    }
  });

  test('a run remembers its way through the sea', () {
    var run = start();
    expect(run.path, isEmpty);
    final way = <int>[];
    while (run.sea == 1 && run.stop is! VoyageOver) {
      final before = run.row;
      run = stepsFrom(run).first();
      if (run.sea == 1) {
        if (run.row > before) {
          way.add(run.column!);
        }
        expect(run.path, way);
        expect(reopened(run).path, way);
      }
    }
    expect(way, hasLength(VoyageMap.length));
    expect(run.path, isEmpty);
    // A run from before this list was kept has no way, not half of one.
    final (later, _) = at<OnMap>((run) => run.row > 1);
    final old = VoyageRun.fromJson(later.toJson()..remove('path'));
    final column = voyage.mapOf(old).nextFrom(old.row + 1, old.column).first;
    expect(voyage.sail(old, column).path, isEmpty);
  });

  test('every island has a name of its own', () {
    for (var seed = 1; seed <= 30; seed++) {
      for (final stop in [start(seed), at<OnMap>((run) => run.sea == 3).$1]) {
        final names = voyage.islandsOf(stop).expand((row) => row).toList();
        expect(names.toSet(), hasLength(names.length));
        expect(voyage.islandsOf(reopened(stop)), voyage.islandsOf(stop));
      }
    }
    expect(voyage.seaOf(start()).name, 'The Shallows');
  });

  test('a pack names seas and islands, and where opponents live', () {
    final leaderId = voyage.leaders.first.id;
    final content = VoyageContent.fromJson({
      'seas': [
        {
          'name': 'Home Sea',
          'islands': ['Boss Bay ', 'One', 'Two'],
        },
      ],
      'opponents': [
        {
          'id': 'boss',
          'name': 'Boss',
          'leaderId': leaderId,
          'kind': 'boss',
          'island': 'Boss Bay',
        },
      ],
    });
    expect(content.problemWith(catalog), isNull);
    final engine = VoyageEngine(catalog, content: content);
    final run = engine.start(
      seed: 3,
      leaderId: engine.startLeaders(3).first.id,
    );
    expect(engine.seaOf(run).name, 'Home Sea');
    final names = engine.islandsOf(run);
    expect(names.last, ['Boss Bay']);
    expect(names.first, unorderedEquals(['One', 'Two']));
    // The rest is filled up.
    final rest = names.expand((row) => row).skip(2).toList();
    expect(defaultSeas.first.islands, containsAll(rest..removeLast()));
    expect(rest.toSet(), hasLength(rest.length));
    for (final islands in [
      ['One', 'One '],
      ['One', ' '],
    ]) {
      expect(
        () => VoyageContent.fromJson({
          'seas': [
            {'name': 'Home Sea', 'islands': islands},
          ],
        }),
        throwsFormatException,
      );
    }
  });

  test('a pack brings the first decks of its Leaders', () {
    final leader = voyage.leaders.first;
    final cards = voyage
        .start(seed: 1, leaderId: leader.id)
        .deck
        .keys
        .take(10)
        .toList();
    VoyageContent content(Map<String, Object?> starts) =>
        VoyageContent.fromJson({'starts': starts});
    List<Object?> deck([int count = 3]) => [
      for (final id in cards) {'cardId': id, 'count': count},
    ];
    final own = content({leader.id.toLowerCase(): deck()});
    expect(own.problemWith(catalog), isNull);
    final engine = VoyageEngine(catalog, content: own);
    for (final seed in [1, 2]) {
      expect(engine.start(seed: seed, leaderId: leader.id).deck, {
        for (final id in cards) id: 3,
      });
    }
    // The others still get one.
    final other = engine.start(seed: 1, leaderId: engine.leaders.last.id);
    expect(other.deckSize, voyageStartSize);

    for (final wrong in [
      {cards.first: deck()},
      {leader.id: deck(2)},
      {leader.id: deck(0)},
      {
        leader.id: [...deck(), deck().first],
      },
      {
        leader.id: [
          {'cardId': leader.id, 'count': 30},
        ],
      },
    ]) {
      expect(
        content(wrong).problemWith(catalog),
        startsWith('voyage.starts'),
        reason: '$wrong',
      );
    }
    expect(
      () => content({leader.id: deck(), leader.id.toLowerCase(): deck()}),
      throwsFormatException,
    );
  });

  test('there is more Energy from sea to sea, for both', () {
    for (final (sea, limit, eachTurn) in [(1, 12, 2), (2, 16, 3), (3, 20, 4)]) {
      final (run, _) = at<BeforeFight>((run) => run.sea == sea);
      final fight = voyage.fight(run.copyWith(treasures: []))!;
      expect(fight.energyLimit, limit);
      expect(fight.terms.p2.moreEnergy, greaterThanOrEqualTo(limit - 10));
      expect(fight.catalog.rules.energyEachTurn, eachTurn);
      expect(
        voyage
            .fight(run.copyWith(treasures: ['maelstrom', 'cargo-hold']))!
            .energyLimit,
        limit + 14,
      );
    }
    // Normal matches stay as they are.
    expect(catalog.rules.energyEachTurn, 2);
    expect(catalog.rules.maxEnergy, 10);
  });

  test('a fight can go beyond ten Energy', () {
    final (run, _) = at<BeforeFight>((run) => run.sea == 3);
    final fight = voyage.fight(run.copyWith(treasures: []))!;
    final engine = GameEngine(fight.catalog);
    GameState done(EngineResult<GameState> result) =>
        (result as EngineOk<GameState>).value;
    var state = done(
      engine.createMatch(
        matchId: 'm',
        p1Deck: fight.playerDeck,
        p2Deck: fight.opponentDeck,
        seed: 1,
        terms: fight.terms,
      ),
    );
    var most = 0;
    // Nobody does anything but end their turns.
    for (var i = 0; i < 80 && !state.isGameOver; i++) {
      final seat = state.pendingPrompt?.player ?? state.activePlayer;
      final action = engine
          .legalActions(state, seat)
          .reduce((a, b) => b is EndMainPhaseAction ? b : a);
      state = done(engine.applyAction(state, seat, action));
      most = max(most, state.p1.totalEnergy - state.p1.energyDeck);
    }
    expect(most, 20);
  });

  test('opponents grow stronger from sea to sea', () {
    VoyageFight fightAt(int sea, FightKind kind) => voyage.fight(
      at<BeforeFight>(
        (run) => run.sea == sea && voyage.fightKindOf(run) == kind,
      ).$1,
    )!;
    final first = fightAt(1, .fight);
    final last = fightAt(3, .boss);
    expect(first.difficulty, BotDifficulty.novice);
    expect(first.opponentUpgrades, 0);
    expect(first.opponentTreasures, isEmpty);
    expect(first.terms.p2, const SeatTerms(moreEnergy: 2));
    expect(last.difficulty, BotDifficulty.tactical);
    expect(last.opponentUpgrades, greaterThan(8));
    expect(last.opponentTreasures.length, greaterThanOrEqualTo(3));
    expect(
      last.opponentDeck.mainDeck.any(
        (entry) => voyage.content.cards.any(
          (card) => entry.cardId.startsWith(card.id),
        ),
      ),
      isTrue,
    );
  });

  test('changed cards leave a run playable, or end it', () {
    final (run, _) = at<AtMarket>();
    final broken = run.copyWith(
      deck: {...run.deck, 'GONE-1': 2},
      upgrades: {
        'GONE-1': ['power'],
        run.deck.keys.first: ['power', 'gone'],
      },
      treasures: ['compass', 'gone'],
    );
    final repaired = voyage.repaired(broken)!;
    expect(repaired.deck, run.deck);
    expect(repaired.upgrades, {
      run.deck.keys.first: ['power'],
    });
    expect(repaired.treasures, ['compass']);
    expect(voyage.repaired(run.copyWith(deck: {'GONE-1': 40})), isNull);

    VoyageStop? stop(VoyageRun run) => voyage.repaired(run)?.stop;
    final kept = run.deck.keys.first;
    final reward =
        stop(
              run.copyWith(
                stop: AtReward(
                  gold: 5,
                  // One is gone, and one is a Leader now.
                  cards: ['GONE-1', 'EX01-001', kept],
                  treasures: const ['gone', 'anchor'],
                ),
              ),
            )!
            as AtReward;
    expect(reward.cards, [kept]);
    expect(reward.treasures, ['anchor']);
    final market =
        stop(
              run.copyWith(
                stop: AtMarket(
                  cards: ['EX01-001', kept],
                  treasures: const ['gone'],
                ),
              ),
            )!
            as AtMarket;
    expect(market.cards, [kept]);
    expect(market.treasures, isEmpty);
    expect(stop(run.copyWith(stop: const AtEncounter('gone'))), isA<OnMap>());
    expect(stop(run.copyWith(stop: const BeforeFight())), isA<OnMap>());
  });

  group('with a pack of its own', () {
    final pack = CardPackManifest.parse(
      jsonEncode({
        ...buildStarterPackManifest().toJson(),
        'packId': 'own',
        'resourceLabel': 'Steam',
        'imageBaseUrl': 'https://example.com/cards/',
        'cards': [
          for (final card in buildStarterPackManifest().cards)
            {
              ...card.toJson(),
              'id': card.id.replaceFirst('EX01', 'OWN'),
              'imagePath': '${card.id}.webp',
            },
        ],
        'voyage': {
          'cards': [
            {
              'id': 'OWN-X1',
              'name': 'Too Much',
              'type': 'character',
              'colors': ['red'],
              'cost': 1,
              'power': 9000,
              'imagePath': 'x1.webp',
            },
          ],
        },
      }),
    );
    final own = VoyageEngine(buildDefaultCorsairCatalog(customPack: pack));

    test('only its cards take part, and everything else has a stand-in', () {
      for (final leader in own.leaders) {
        expect(leader.id, startsWith('OWN-'));
      }
      final run = own.start(seed: 4, leaderId: 'OWN-001');
      expect(run.deck.keys, everyElement(startsWith('OWN-')));
      final fight = own.fight(own.sail(run, 0))!;
      expect(fight.opponent.leaderId, startsWith('OWN-'));
      expect(
        fight.opponentDeck.mainDeck,
        everyElement(
          isA<DeckEntry>().having((e) => e.cardId, 'id', startsWith('OWN-')),
        ),
      );
      expect(own.content.treasures, isNotEmpty);
      expect(own.content.encounters, isNotEmpty);
    });

    test('changed cards keep their pictures, and the words are its own', () {
      final run = own
          .sail(own.start(seed: 4, leaderId: 'OWN-001'), 0)
          .copyWith(
            deck: {'OWN-002': 30, 'OWN-X1': 2},
            upgrades: {
              'OWN-002': ['energy'],
              'OWN-X1': ['power'],
            },
          );
      final fight = own.fight(run)!;
      final [lookout, custom] = [
        for (final entry in fight.playerDeck.mainDeck)
          fight.catalog.require(entry.cardId),
      ];
      expect(
        '${fight.catalog.imageUriFor(lookout)}',
        'https://example.com/cards/EX01-002.webp',
      );
      expect(
        '${fight.catalog.imageUriFor(custom)}',
        'https://example.com/cards/x1.webp',
      );
      // Also before a fight, when they are in no catalog yet.
      final base = own.base;
      expect(
        '${base.imageUriFor(own.cardIn(run, 'OWN-X1'))}',
        'https://example.com/cards/x1.webp',
      );
      expect(
        '${base.imageUriFor(own.cardIn(run, 'OWN-002'))}',
        'https://example.com/cards/EX01-002.webp',
      );
      expect(own.cardIn(run, 'OWN-002').printedId, 'OWN-002');
      expect(lookout.effectText, contains('add 1 rested Steam'));
      expect(own.treasure('battery').text, contains('1 Steam'));
    });

    test('a boss has a Leader and a deck that no player can have', () {
      final json =
          jsonDecode(jsonEncode(pack.toJson())) as Map<String, Object?>;
      final voyageJson = json['voyage']! as Map<String, Object?>;
      (voyageJson['cards']! as List<Object?>).add({
        'id': 'OWN-X2',
        'name': 'The Admiral',
        'type': 'leader',
        'colors': ['red', 'purple'],
        'life': 40,
        'power': 7000,
        'imagePath': 'x2.webp',
      });
      final nobody = {'name': 'Nobody', 'kind': 'boss'};
      voyageJson['opponents'] = [
        {
          'id': 'admiral',
          'name': 'The Admiral',
          'kind': 'boss',
          'leaderId': 'OWN-X2',
        },
        // The pool has no card for this one, so it stays away.
        {...nobody, 'id': 'nobody', 'leaderId': 'OWN-X3'},
      ];
      (voyageJson['cards']! as List<Object?>).add({
        'id': 'OWN-X3',
        'name': 'Nobody',
        'type': 'leader',
        'colors': ['yellow'],
        'life': 4,
        'power': 5000,
      });
      voyageJson['pool'] = [
        for (final card in pack.cards)
          if (!card.colors.contains(CardColor.yellow)) card.id,
      ];
      final engine = VoyageEngine(
        buildDefaultCorsairCatalog(customPack: .parse(jsonEncode(json))),
      );
      for (var seed = 1; seed <= 10; seed++) {
        final leaders = engine.startLeaders(seed);
        expect(leaders.map((leader) => leader.id), isNot(contains('OWN-X2')));
        final run = engine
            .start(seed: seed, leaderId: leaders.first.id)
            .movedTo(
              sea: 1 + seed % 3,
              row: VoyageMap.length - 1,
              column: 0,
              stop: const BeforeFight(),
            );
        final fight = engine.fight(run)!;
        final leader = fight.catalog.require(fight.opponentDeck.leaderId);
        expect(leader.name, 'The Admiral');
        expect(leader.life, maxVoyageLife);
        expect(
          '${fight.catalog.imageUriFor(leader)}',
          'https://example.com/cards/x2.webp',
        );
        final match = GameEngine(fight.catalog).createMatch(
          matchId: fight.id,
          p1Deck: fight.playerDeck,
          p2Deck: fight.opponentDeck,
          seed: fight.seed,
          terms: fight.terms,
        );
        expect(match, isA<EngineOk<GameState>>());
      }
    });
  });

  test('no upgrade is offered that a treasure gives already', () {
    final (run, _) = at<AtHarbor>();
    final cheap = run.deck.keys.firstWhere(
      (id) => voyage.card(id).type == .character && voyage.card(id).cost! <= 3,
    );
    List<String> offers(VoyageRun run) => [
      for (final upgrade in voyage.upgradesFor(run, cheap)) upgrade.id,
    ];
    final seeds = [for (var seed = 1; seed <= 40; seed++) seed];
    VoyageRun other(int seed) => VoyageRun(
      seed: seed,
      leaderId: run.leaderId,
      deck: run.deck,
      lives: 3,
      gold: 0,
    );
    expect(seeds.expand((seed) => offers(other(seed))), contains('rush'));
    expect(
      seeds.expand(
        (seed) => offers(other(seed).copyWith(treasures: ['black-sail'])),
      ),
      isNot(contains('rush')),
    );
  });

  test('nobody pays for something that a pack does not have', () {
    final (run, _) = at<AtEncounter>();
    final without = VoyageEngine(
      catalog,
      content: VoyageContent(treasures: voyage.content.treasures),
    );
    const trade = EncounterChoice(label: '', lostCards: 1, customCards: 1);
    expect(voyage.canChoose(run, trade), isTrue);
    expect(without.canChoose(run, trade), isFalse);
    const rest = EncounterChoice(label: '', gold: -20, lives: 1);
    final rich = run.copyWith(gold: 50);
    expect(voyage.canChoose(rich.copyWith(lives: 2), rest), isTrue);
    expect(voyage.canChoose(rich.copyWith(lives: 3), rest), isFalse);
    const free = EncounterChoice(label: '', customCards: 1);
    expect(without.canChoose(run, free), isTrue);
    const bid = EncounterChoice(label: '', lives: -1, treasures: 1);
    final all = [for (final treasure in voyage.content.treasures) treasure.id];
    expect(voyage.canChoose(run.copyWith(lives: 3), bid), isTrue);
    expect(
      voyage.canChoose(run.copyWith(lives: 3, treasures: all), bid),
      isFalse,
    );
  });

  test('nobody is met twice in a sea', () {
    for (var seed = 1; seed <= 60; seed++) {
      final met = <String>[];
      for (var row = 0; row < VoyageMap.length; row++) {
        for (var column = 0; column < 3; column++) {
          final there = start(seed);
          final row0 = voyage.mapOf(there).rows[row];
          if (column >= row0.length || row0[column] != VoyagePlace.fight) {
            continue;
          }
          final fight = voyage.fight(
            there.movedTo(
              sea: 1,
              row: row,
              column: column,
              stop: const BeforeFight(),
            ),
          )!;
          met.add(fight.opponent.id);
          break;
        }
      }
      expect(met.toSet(), hasLength(met.length));
    }
  });

  test('there are no voyages where the rules deal too many cards', () {
    final rules = jsonDecode(builtInRulesJson) as Map<String, Object?>;
    (rules['setup']! as Map<String, Object?>)['hand'] = 20;
    final other = VoyageEngine(
      CardCatalog.merge(catalog.packs, rules: .fromJson(rules)),
    );
    expect(other.leaders, isEmpty);
    expect(other.startLeaders(1), isEmpty);
  });

  test('a fight follows the rules of the game, and uses its words', () {
    final rules = jsonDecode(builtInRulesJson) as Map<String, Object?>;
    (rules['energy']! as Map<String, Object?>)['max'] = 3;
    (rules['setup']! as Map<String, Object?>)['hand'] = 6;
    final other = VoyageEngine(
      CardCatalog.merge(
        catalog.packs,
        resourceLabel: 'Steam',
        rules: .fromJson(rules),
      ),
    );
    final run = other
        .sail(other.start(seed: 1, leaderId: 'EX01-001'), 0)
        .copyWith(treasures: ['compass', 'storm-engine', 'battery']);
    final fight = other.fight(run)!;
    expect(fight.catalog.rules.openingHand, 6);
    expect(fight.terms.p1.extraEnergy, 3);
    expect(
      other.content.cards.map((card) => card.effectText).join(),
      allOf(contains('2 active Steam'), isNot(contains('Energy'))),
    );
  });

  test('a custom card with the picture of a normal one is marked', () {
    CardDefinition own(String id, String image) => CardDefinition.fromJson({
      ...catalog.require('EX01-002').toJson(),
      'id': id,
      'imagePath': image,
    });
    final content = VoyageContent(
      cards: [own('VOY-001', 'a.webp'), own('VOY-002', 'b.webp')],
    );
    final engine = VoyageEngine(
      CardCatalog.merge([
        ...catalog.packs,
        CardPackManifest(
          packId: 'own',
          name: 'Own',
          version: '1',
          imageBaseUrl: Uri.parse('https://example.com/own/'),
          cards: [own('OWN-001', 'a.webp')],
          voyage: content,
        ),
        // Another picture with the same path.
        CardPackManifest(
          packId: 'other',
          name: 'Other',
          version: '1',
          imageBaseUrl: Uri.parse('https://example.com/other/'),
          cards: [own('OTH-001', 'a.webp')],
        ),
      ]),
      content: content,
    );
    expect(engine.card('VOY-001').changes?.pictured?.id, 'OWN-001');
    final drawn = engine.card('VOY-002').changes;
    expect((drawn != null, drawn?.pictured), (true, null));
    expect(engine.card('OWN-001').changes, isNull);
  });

  test('the news of an encounter name the cards that changed', () {
    var hasNews = false;
    for (var seed = 1; seed <= 5; seed++) {
      final run = start(seed);
      for (final encounter in voyage.content.encounters) {
        for (final (index, choice) in encounter.choices.indexed) {
          final before = run.copyWith(
            gold: 200,
            stop: AtEncounter(encounter.id),
          );
          final after = voyage.choose(before, index);
          final changed = {
            for (final id in after.deck.keys)
              if (after.deck[id]! > (before.deck[id] ?? 0) ||
                  after.upgrades[id]?.length != before.upgrades[id]?.length)
                id,
          };
          final stop = after.stop;
          final named = stop is AfterEncounter ? stop.cards : const <String>[];
          expect(named.toSet(), changed, reason: '${encounter.id} $choice');
          expect(named.length, changed.length);
          hasNews |= named.isNotEmpty;
          if (stop is AfterEncounter) {
            expect((reopened(after).stop as AfterEncounter).cards, stop.cards);
          }
        }
      }
    }
    expect(hasNews, isTrue);

    // One from before there were cards in it, and one whose card is gone.
    final old = VoyageStop.fromJson(const {
      'kind': 'news',
      'news': ['A'],
    });
    expect((old as AfterEncounter).cards, isEmpty);
    final gone = voyage.repaired(
      start().copyWith(stop: const AfterEncounter(['A'], cards: ['GONE-1'])),
    );
    expect((gone!.stop as AfterEncounter).cards, isEmpty);
  });
}

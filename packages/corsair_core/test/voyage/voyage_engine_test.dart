import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final voyage = VoyageEngine(catalog);

  VoyageRun start([int seed = 1]) =>
      voyage.start(seed: seed, leaderId: voyage.startLeaders(seed).first.id);

  VoyageRun reopened(VoyageRun run) => VoyageRun.fromJson(
    jsonDecode(jsonEncode(run.toJson())) as Map<String, Object?>,
  );

  /// Every step that a player could take from [run].
  List<VoyageRun Function()> stepsFrom(VoyageRun run) => switch (run.stop) {
    OnMap() => [
      for (final column in voyage.mapOf(run).nextFrom(run.row + 1, run.column))
        () => voyage.sail(run, column),
    ],
    BeforeFight() => [
      // Four of five, so that some get to the end.
      for (var i = 0; i < 4; i++)
        () => voyage.finishFight(run, hasWon: true, lifeLeft: i),
      () => voyage.finishFight(run, hasWon: false),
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
            ? voyage.finishFight(run, hasWon: true)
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
    final again = voyage.finishFight(first, hasWon: false);
    expect(again.lives, maxVoyageLives - 1);
    final (a, b) = (voyage.fight(first)!, voyage.fight(again)!);
    expect(b.id, isNot(a.id));
    expect(b.seed, isNot(a.seed));
    expect(b.opponentDeck.toJson(), a.opponentDeck.toJson());

    var run = again;
    run = voyage.finishFight(run, hasWon: false);
    run = voyage.finishFight(run, hasWon: false);
    expect(run.stop, isA<VoyageOver>());
    expect((run.stop as VoyageOver).hasWon, isFalse);
    expect(voyage.finishFight(run, hasWon: true), same(run));
  });

  test('a win gives gold, more for Life that is left, and one card', () {
    final fight = voyage.sail(start(), 0);
    final close = voyage.finishFight(fight, hasWon: true);
    final easy = voyage.finishFight(fight, hasWon: true, lifeLeft: 4);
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
    expect(fight.terms.p1, const SeatTerms(extraCards: 1, extraEnergy: 2));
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
    expect(first.terms.p2, const SeatTerms());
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
      expect(lookout.effectText, contains('add 1 rested Steam'));
      expect(own.treasure('battery').text, contains('1 Steam'));
    });
  });
}

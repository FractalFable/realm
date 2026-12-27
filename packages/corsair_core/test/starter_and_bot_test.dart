import 'package:corsair_core/src/ability.dart';
import 'package:corsair_core/src/card_catalog.dart';
import 'package:corsair_core/src/deck.dart';
import 'package:corsair_core/src/game_engine.dart';
import 'package:corsair_core/src/game_rules.dart';
import 'package:corsair_core/src/game_state.dart';
import 'package:corsair_core/src/solo_bot.dart';
import 'package:corsair_core/src/starter_pack.dart';
import 'package:test/test.dart';

void main() {
  final manifest = buildStarterPackManifest();
  final catalog = buildStarterCatalog();
  final engine = GameEngine(catalog);
  final bot = SoloBot(catalog);

  group('Starter Pack Manifest & Catalog', () {
    test('uses neutral metadata with zero hardcoded URLs and full scripts', () {
      expect(manifest.packId, 'ex01-starter');
      expect(manifest.version, '1.0.0');
      expect(manifest.imageBaseUrl, isNull);
      expect(manifest.cards, isNotEmpty);

      for (final card in manifest.cards) {
        expect(card.imagePath, isNull);
        expect(card.effectText, isNot(contains('http://')));
        expect(card.effectText, isNot(contains('https://')));
        expect(
          card.isUnscripted,
          isFalse,
          reason: '${card.id} (${card.name}) should have scripted abilities.',
        );
      }

      // Manifest JSON round-trip preserves all card definitions cleanly.
      final roundTrip = CardPackManifest.fromJson(manifest.toJson());
      expect(roundTrip.packId, manifest.packId);
      expect(roundTrip.version, manifest.version);
      expect(roundTrip.cards.length, manifest.cards.length);
    });

    test('includes one 5-Life 5000-Power scripted Leader per CardColor', () {
      final leaders = catalog.search(type: .leader);
      expect(leaders.length, CardColor.values.length);

      for (final color in CardColor.values) {
        final matching = [
          for (final l in leaders)
            if (l.colors.contains(color)) l,
        ];
        expect(matching.length, 1, reason: 'Expected 1 Leader for $color.');
        final leader = matching.single;
        expect(leader.life, 5);
        expect(leader.power, 5000);
        expect(
          leader.abilities.any(
            (a) => a.trigger == .activateMain || a.trigger == .whenAttacking,
          ),
          isTrue,
          reason: 'Leader ${leader.id} must have a scripted active ability.',
        );
      }
    });

    test('covers every color identity mechanic across all 6 colors', () {
      bool hasEffect<T extends EffectStep>(CardColor color) => catalog
          .search(color: color)
          .any((c) => c.abilities.any((a) => a.effects.any((e) => e is T)));

      bool hasKeyword(CardColor color, CardKeyword keyword) =>
          catalog.search(color: color).any((c) => c.hasKeyword(keyword));

      // Red: Rush, +2000 Counter, Main+Counter Event, SearchTopDeck, On Play buff
      expect(hasKeyword(.red, .rush), isTrue);
      expect(catalog.search(color: .red).any((c) => c.counter == 2000), isTrue);
      expect(
        catalog
            .search(color: .red, type: .event)
            .any(
              (c) =>
                  c.abilitiesFor(.onPlay).isNotEmpty &&
                  c.abilitiesFor(.counter).isNotEmpty,
            ),
        isTrue,
      );
      expect(hasEffect<SearchTopDeckEffect>(.red), isTrue);
      expect(hasEffect<ModifyPowerEffect>(.red), isTrue);

      // Green: Blocker, RestTarget, SetActive, Stage
      expect(hasKeyword(.green, .blocker), isTrue);
      expect(hasEffect<RestTargetEffect>(.green), isTrue);
      expect(hasEffect<SetActiveEffect>(.green), isTrue);
      expect(catalog.search(color: .green, type: .stage), isNotEmpty);

      // Blue: BounceToHand, BottomDeck, DrawCards, Blocker
      expect(hasEffect<BounceToHandEffect>(.blue), isTrue);
      expect(hasEffect<BottomDeckEffect>(.blue), isTrue);
      expect(hasEffect<DrawCardsEffect>(.blue), isTrue);
      expect(hasKeyword(.blue, .blocker), isTrue);

      // Purple: AddEnergy, ReturnEnergyCost, Blocker, Rush + DoubleAttack boss
      expect(hasEffect<AddEnergyEffect>(.purple), isTrue);
      expect(
        catalog
            .search(color: .purple)
            .any(
              (c) => c.abilities.any(
                (a) => a.costs.any((cost) => cost is ReturnEnergyCost),
              ),
            ),
        isTrue,
      );
      expect(hasKeyword(.purple, .blocker), isTrue);
      expect(
        catalog
            .search(color: .purple)
            .any((c) => c.hasKeyword(.rush) && c.hasKeyword(.doubleAttack)),
        isTrue,
      );

      // Black: ModifyCost, KoTarget (maxCost), Blocker, Banish
      expect(hasEffect<ModifyCostEffect>(.black), isTrue);
      expect(
        catalog
            .search(color: .black)
            .any(
              (c) => c.abilities.any(
                (a) => a.effects.any(
                  (e) => e is KoTargetEffect && e.target.maxCost != null,
                ),
              ),
            ),
        isTrue,
      );
      expect(hasKeyword(.black, .blocker), isTrue);
      expect(hasKeyword(.black, .banish), isTrue);

      // Yellow: LifeTrigger, RecoverLife, TrashTopLife, DoubleAttack, Blocker
      expect(
        catalog
            .search(color: .yellow)
            .any((c) => c.abilitiesFor(.lifeTrigger).isNotEmpty),
        isTrue,
      );
      expect(hasEffect<RecoverLifeFromDeckEffect>(.yellow), isTrue);
      expect(hasEffect<TrashTopLifeEffect>(.yellow), isTrue);
      expect(hasKeyword(.yellow, .doubleAttack), isTrue);
      expect(hasKeyword(.yellow, .blocker), isTrue);
    });
  });

  group('Starter Decks Validation & Decklist Text Round-Trip', () {
    for (final color in CardColor.values) {
      test(
        '${color.name} starter deck is tournament-legal and round-trips',
        () {
          final deck = buildStarterDeck(color);
          expect(deck.mainDeckCount, GameRules.builtIn.minDeckSize);

          final issues = validateDeck(deck, catalog);
          expect(issues, isEmpty, reason: 'Unexpected issues: $issues');

          final formatted = formatDeckListText(deck);
          final parsed = parseDeckListText(
            formatted,
            catalog: catalog,
            name: deck.name,
          );
          expect(
            parsed.isValid,
            isTrue,
            reason: 'Parse issues: ${parsed.issues}',
          );
          expect(parsed.deck!.leaderId, deck.leaderId);
          expect(parsed.deck!.mainDeckCount, GameRules.builtIn.minDeckSize);
          expect(formatDeckListText(parsed.deck!), formatted);
        },
      );
    }
  });

  group('SoloBot Heuristics', () {
    test('mulligans a hand with zero <=3 cost plays and keeps early plays', () {
      final base = engine
          .createMatch(
            matchId: 'mulligan-test',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.green),
            seed: 42,
          )
          .valueOrNull!;

      final highCostHand = [
        for (var i = 0; i < 5; i++)
          CardInstance(instanceId: 'hi_$i', cardId: 'EX01-006'),
      ];
      final brickedState = base.copyWith(
        phase: .mulligan,
        p1: base.p1.copyWith(hand: highCostHand),
        pendingPrompt: const MulliganPrompt(player: .p1),
      );
      final mulliganChoice = bot.chooseAction(brickedState, .p1);
      expect(mulliganChoice, isA<MulliganAction>());
      expect((mulliganChoice as MulliganAction).keepHand, isFalse);

      final curveHand = [
        CardInstance(instanceId: 'lo_0', cardId: 'EX01-002'),
        for (var i = 1; i < 5; i++)
          CardInstance(instanceId: 'hi_$i', cardId: 'EX01-006'),
      ];
      final goodState = brickedState.copyWith(
        p1: base.p1.copyWith(hand: curveHand),
      );
      final keepChoice = bot.chooseAction(goodState, .p1);
      expect(keepChoice, isA<MulliganAction>());
      expect((keepChoice as MulliganAction).keepHand, isTrue);
    });

    test('blocks lethal attacks and declines to block failing attacks', () {
      final base = engine
          .createMatch(
            matchId: 'block-test',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.green),
            seed: 99,
          )
          .valueOrNull!;

      final attacker = CardInstance(
        instanceId: 'p1_atk',
        cardId: 'EX01-012', // 6000 power
        rested: true,
        turnPlayed: 1,
      );
      final blocker = CardInstance(
        instanceId: 'p2_blk',
        cardId: 'EX01-016', // 2-cost 2000 Blocker
        turnPlayed: 2,
      );
      final lethalBattle = base.copyWith(
        turnNumber: 5,
        activePlayer: .p1,
        phase: .main,
        clearPrompt: true,
        p1: base.p1.copyWith(characters: [attacker]),
        p2: base.p2.copyWith(characters: [blocker], life: const []),
        battle: const ActiveBattle(
          attackerSeat: .p1,
          attackerInstanceId: 'p1_atk',
          defenderSeat: .p2,
          targetInstanceId: 'p2_leader',
          step: .block,
        ),
      );

      final blockAction = bot.chooseAction(lethalBattle, .p2);
      expect(blockAction, isA<DeclareBlockerAction>());
      expect((blockAction as DeclareBlockerAction).blockerInstanceId, 'p2_blk');

      // Weak attacker (2000 < 5000 Leader): should decline to block.
      final weakAttacker = CardInstance(
        instanceId: 'p1_weak',
        cardId: 'EX01-002', // 2000 power
        rested: true,
        turnPlayed: 1,
      );
      final weakBattle = lethalBattle.copyWith(
        p1: base.p1.copyWith(characters: [weakAttacker]),
        battle: const ActiveBattle(
          attackerSeat: .p1,
          attackerInstanceId: 'p1_weak',
          defenderSeat: .p2,
          targetInstanceId: 'p2_leader',
          step: .block,
        ),
      );
      final passBlock = bot.chooseAction(weakBattle, .p2);
      expect(passBlock, isA<DeclareBlockerAction>());
      expect((passBlock as DeclareBlockerAction).blockerInstanceId, isNull);
    });

    test('counters cleanly without over-spending and skips unsaveable hits', () {
      final base = engine
          .createMatch(
            matchId: 'counter-test',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.blue),
            seed: 77,
          )
          .valueOrNull!;

      final c1000 = CardInstance(instanceId: 'h_1k', cardId: 'EX01-037');
      final c2000 = CardInstance(instanceId: 'h_2k', cardId: 'EX01-038');

      // 5000 Leader vs 5000 Leader -> needs +1000; picks +1000 card, not +2000.
      final tiedBattle = base.copyWith(
        turnNumber: 4,
        activePlayer: .p1,
        phase: .main,
        clearPrompt: true,
        p1: base.p1.copyWith(leader: base.p1.leader.copyWith(rested: true)),
        p2: base.p2.copyWith(hand: [c2000, c1000], life: const []),
        battle: const ActiveBattle(
          attackerSeat: .p1,
          attackerInstanceId: 'p1_leader',
          defenderSeat: .p2,
          targetInstanceId: 'p2_leader',
          step: .counter,
        ),
      );
      final pick1k = bot.chooseAction(tiedBattle, .p2);
      expect(pick1k, isA<PlayCounterCardAction>());
      expect((pick1k as PlayCounterCardAction).handInstanceId, 'h_1k');

      // Already winning (counterPowerBonus = 1000 -> 6000 > 5000): must pass.
      final alreadySafe = tiedBattle.copyWith(
        battle: tiedBattle.battle!.copyWith(counterPowerBonus: 1000),
      );
      expect(bot.chooseAction(alreadySafe, .p2), isA<PassCounterStepAction>());

      // Unsaveable 12000 attack vs 5000 Leader with only 3000 total counter:
      // must pass rather than wasting hand cards.
      final massiveBattle = tiedBattle.copyWith(
        p1: base.p1.copyWith(
          leader: base.p1.leader.copyWith(rested: true, attachedEnergy: 7),
        ),
      );
      expect(
        bot.chooseAction(massiveBattle, .p2),
        isA<PassCounterStepAction>(),
      );
    });
  });

  group('Bot-vs-Bot Full Match Simulations', () {
    GameState simulateMatch({
      required String matchId,
      required CardColor p1Color,
      required CardColor p2Color,
      required int seed,
      int maxSteps = 400,
    }) {
      final created = engine.createMatch(
        matchId: matchId,
        p1Deck: buildStarterDeck(p1Color),
        p2Deck: buildStarterDeck(p2Color),
        seed: seed,
      );
      expect(created.isOk, isTrue, reason: '${created.errorOrNull}');
      var state = created.valueOrNull!;

      expect(state.p1.totalEnergy, GameRules.builtIn.maxEnergy);
      expect(state.p2.totalEnergy, GameRules.builtIn.maxEnergy);

      var steps = 0;
      while (!state.isGameOver && steps < maxSteps) {
        final actor = _nextActor(state);
        final action = bot.chooseAction(state, actor);
        final result = engine.applyAction(state, actor, action);
        expect(
          result.isOk,
          isTrue,
          reason:
              'Step $steps (${actor.name}, phase=${state.phase}, '
              'action=${action.toJson()}): ${result.errorOrNull}',
        );
        state = result.valueOrNull!;
        steps++;

        // Verify Energy conservation after EVERY SINGLE ACTION.
        expect(
          state.p1.totalEnergy,
          GameRules.builtIn.maxEnergy,
          reason: 'P1 Energy conservation violated at step $steps ($action)',
        );
        expect(
          state.p2.totalEnergy,
          GameRules.builtIn.maxEnergy,
          reason: 'P2 Energy conservation violated at step $steps ($action)',
        );

        // Verify 50 main-deck card conservation after EVERY SINGLE ACTION.
        expect(
          _totalMainDeckCards(state, .p1),
          GameRules.builtIn.minDeckSize,
          reason: 'P1 card conservation violated at step $steps ($action)',
        );
        expect(
          _totalMainDeckCards(state, .p2),
          GameRules.builtIn.minDeckSize,
          reason: 'P2 card conservation violated at step $steps ($action)',
        );
      }

      expect(
        state.isGameOver,
        isTrue,
        reason:
            'Match $matchId (${p1Color.name} vs ${p2Color.name}) did not '
            'finish within $maxSteps steps (turn=${state.turnNumber}, '
            'p1Life=${state.p1.life.length}, p2Life=${state.p2.life.length}).',
      );
      expect(state.winner, isNotNull);
      expect(state.endReason, isNotNull);
      return state;
    }

    test('Red vs Green completes with Energy and card conservation', () {
      final finalState = simulateMatch(
        matchId: 'sim-red-green',
        p1Color: .red,
        p2Color: .green,
        seed: 1001,
      );
      expect(finalState.turnNumber, greaterThanOrEqualTo(3));
    });

    test('Blue vs Purple completes with Energy and card conservation', () {
      final finalState = simulateMatch(
        matchId: 'sim-blue-purple',
        p1Color: .blue,
        p2Color: .purple,
        seed: 2002,
      );
      expect(finalState.turnNumber, greaterThanOrEqualTo(3));
    });

    test('Black vs Yellow completes with Energy and card conservation', () {
      final finalState = simulateMatch(
        matchId: 'sim-black-yellow',
        p1Color: .black,
        p2Color: .yellow,
        seed: 3003,
      );
      expect(finalState.turnNumber, greaterThanOrEqualTo(3));
    });

    test('cross-color soak across all 6 colors and multiple seeds', () {
      const matchups = [
        (CardColor.red, CardColor.yellow, 4101),
        (CardColor.green, CardColor.black, 4202),
        (CardColor.blue, CardColor.red, 4303),
        (CardColor.purple, CardColor.green, 4404),
        (CardColor.black, CardColor.blue, 4505),
        (CardColor.yellow, CardColor.purple, 4606),
      ];
      for (final (c1, c2, seed) in matchups) {
        final result = simulateMatch(
          matchId: 'soak-${c1.name}-${c2.name}',
          p1Color: c1,
          p2Color: c2,
          seed: seed,
        );
        expect(result.isGameOver, isTrue);
      }
    });

    test('bot simulation is 100% deterministic for identical seeds', () {
      final runA = simulateMatch(
        matchId: 'det-a',
        p1Color: .red,
        p2Color: .blue,
        seed: 7777,
      );
      final runB = simulateMatch(
        matchId: 'det-b',
        p1Color: .red,
        p2Color: .blue,
        seed: 7777,
      );
      expect(runA.winner, runB.winner);
      expect(runA.endReason, runB.endReason);
      expect(runA.turnNumber, runB.turnNumber);
      expect(runA.sequence, runB.sequence);
    });
  });
}

PlayerSeat _nextActor(GameState state) {
  final prompt = state.pendingPrompt;
  if (prompt != null) {
    return prompt.player;
  }
  final battle = state.battle;
  if (battle != null) {
    return battle.defenderSeat;
  }
  return state.activePlayer;
}

int _totalMainDeckCards(GameState state, PlayerSeat seat) {
  final board = state.boardOf(seat);
  var total =
      board.deck.length +
      board.hand.length +
      board.life.length +
      board.trash.length +
      board.characters.length +
      (board.stage != null ? 1 : 0);

  final prompt = state.pendingPrompt;
  if (prompt is SelectFromRevealedPrompt && prompt.player == seat) {
    total += prompt.revealedCards.length;
  } else if (prompt is LifeTriggerPrompt && prompt.player == seat) {
    total += 1;
  }
  return total;
}

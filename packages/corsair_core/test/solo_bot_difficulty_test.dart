import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildStarterCatalog();
  final engine = GameEngine(catalog);

  List<GameAction> playMatch({
    required SoloBot p1Bot,
    required SoloBot p2Bot,
    required CardColor p1Color,
    required CardColor p2Color,
    required int seed,
    int maxSteps = 400,
    void Function(GameState)? onFinalState,
  }) {
    final created = engine.createMatch(
      matchId: 'diff-$seed-${p1Color.name}-${p2Color.name}',
      p1Deck: buildStarterDeck(p1Color),
      p2Deck: buildStarterDeck(p2Color),
      seed: seed,
    );
    expect(created.isOk, isTrue, reason: '${created.errorOrNull}');
    var state = created.valueOrNull!;
    final actions = <GameAction>[];
    var steps = 0;
    while (!state.isGameOver && steps < maxSteps) {
      final actor = _nextActor(state);
      final bot = actor == .p1 ? p1Bot : p2Bot;
      final action = bot.chooseAction(state, actor);
      final result = engine.applyAction(state, actor, action);
      expect(
        result.isOk,
        isTrue,
        reason:
            'Illegal action at step $steps by ${bot.difficulty.name} '
            '(${actor.name}, phase=${state.phase.name}, action=${action.toJson()}): '
            '${result.errorOrNull}',
      );
      state = result.valueOrNull!;
      actions.add(action);
      steps++;
      expect(state.p1.totalEnergy, energyDeckSize);
      expect(state.p2.totalEnergy, energyDeckSize);
    }
    expect(
      state.isGameOver,
      isTrue,
      reason:
          'Match did not finish in $maxSteps steps '
          '(p1=${p1Bot.difficulty.name}, p2=${p2Bot.difficulty.name}, '
          'turn=${state.turnNumber}, p1Life=${state.p1.life.length}, '
          'p2Life=${state.p2.life.length})',
    );
    onFinalState?.call(state);
    return actions;
  }

  group('BotDifficulty enum & default backwards compatibility', () {
    test('fromName parses case-insensitively and rejects unknown values', () {
      expect(BotDifficulty.fromName('novice'), BotDifficulty.novice);
      expect(BotDifficulty.fromName('STANDARD'), BotDifficulty.standard);
      expect(BotDifficulty.fromName('  Tactical '), BotDifficulty.tactical);
      expect(() => BotDifficulty.fromName('grandmaster'), throwsArgumentError);
    });

    test('SoloBot defaults to standard difficulty', () {
      final defaultBot = SoloBot(catalog);
      expect(defaultBot.difficulty, BotDifficulty.standard);
      expect(
        SoloBot(catalog, difficulty: .tactical).difficulty,
        BotDifficulty.tactical,
      );
    });

    test('BotDifficulty is exported from package:corsair_core', () {
      expect(BotDifficulty.values, [
        BotDifficulty.novice,
        BotDifficulty.standard,
        BotDifficulty.tactical,
      ]);
    });
  });

  group('Determinism & Energy conservation across all 3 tiers', () {
    for (final difficulty in BotDifficulty.values) {
      test(
        '${difficulty.name} is deterministic with zero illegal moves and Energy=10',
        () {
          final bot = SoloBot(catalog, difficulty: difficulty);
          GameState? endA;
          GameState? endB;
          final runA = playMatch(
            p1Bot: bot,
            p2Bot: bot,
            p1Color: .red,
            p2Color: .blue,
            seed: 5150,
            onFinalState: (s) => endA = s,
          );
          final runB = playMatch(
            p1Bot: bot,
            p2Bot: bot,
            p1Color: .red,
            p2Color: .blue,
            seed: 5150,
            onFinalState: (s) => endB = s,
          );

          expect(
            runA.map((a) => a.toJson()).toList(),
            runB.map((a) => a.toJson()).toList(),
          );
          expect(endA!.winner, endB!.winner);
          expect(endA!.sequence, endB!.sequence);
        },
      );
    }
  });

  group('Tactical zero-cheating invariant', () {
    test('ignores opponent hand cards, face-down life IDs, and deck order', () {
      final tactical = SoloBot(catalog, difficulty: .tactical);
      final base = engine
          .createMatch(
            matchId: 'zero-cheat',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.yellow),
            seed: 4242,
          )
          .valueOrNull!;

      final stateA = base.copyWith(
        turnNumber: 5,
        activePlayer: .p1,
        phase: .main,
        clearPrompt: true,
        p1: base.p1.copyWith(
          activeEnergy: 4,
          restedEnergy: 0,
          energyDeck: 6,
          characters: [
            CardInstance(
              instanceId: 'p1_c1',
              cardId: 'EX01-002',
              turnPlayed: 3,
            ),
          ],
        ),
        p2: base.p2.copyWith(
          activeEnergy: 2,
          restedEnergy: 2,
          energyDeck: 6,
          hand: [
            CardInstance(instanceId: 'p2_h1', cardId: 'EX01-038'),
            CardInstance(instanceId: 'p2_h2', cardId: 'EX01-037'),
          ],
          life: [CardInstance(instanceId: 'p2_l1', cardId: 'EX01-065')],
          deck: [
            for (var i = 0; i < base.p2.deck.length; i++)
              CardInstance(instanceId: 'p2_da_$i', cardId: 'EX01-066'),
          ],
        ),
      );

      final stateB = stateA.copyWith(
        rngState: 987654321,
        p2: stateA.p2.copyWith(
          hand: [
            CardInstance(instanceId: 'p2_h1', cardId: 'EX01-002'),
            CardInstance(instanceId: 'p2_h2', cardId: 'EX01-002'),
          ],
          life: [CardInstance(instanceId: 'p2_l1', cardId: 'EX01-002')],
          deck: [
            for (var i = 0; i < stateA.p2.deck.length; i++)
              CardInstance(instanceId: 'p2_db_$i', cardId: 'EX01-002'),
          ],
        ),
      );

      expect(
        tactical.chooseAction(stateA, .p1).toJson(),
        tactical.chooseAction(stateB, .p1).toJson(),
      );

      // Also verify during attack counter/block decision and with granted keywords.
      final attackStateA = stateA.copyWith(
        activePlayer: .p2,
        p1: stateA.p1.copyWith(
          life: [CardInstance(instanceId: 'p1_l1', cardId: 'EX01-002')],
          characters: [
            CardInstance(
              instanceId: 'p1_blk',
              cardId: 'EX01-016',
              turnPlayed: 2,
            ),
          ],
        ),
        p2: stateA.p2.copyWith(
          characters: [
            CardInstance(
              instanceId: 'p2_atk',
              cardId: 'EX01-012',
              rested: true,
              turnPlayed: 2,
            ),
          ],
        ),
        battle: const ActiveBattle(
          attackerSeat: .p2,
          attackerInstanceId: 'p2_atk',
          defenderSeat: .p1,
          targetInstanceId: 'p1_leader',
          step: .block,
        ),
      );
      final attackStateB = attackStateA.copyWith(
        p2: attackStateA.p2.copyWith(
          hand: [
            CardInstance(instanceId: 'p2_h1', cardId: 'EX01-012'),
            CardInstance(instanceId: 'p2_h2', cardId: 'EX01-012'),
          ],
          life: [CardInstance(instanceId: 'p2_l1', cardId: 'EX01-012')],
          deck: stateB.p2.deck,
        ),
      );
      expect(
        tactical.chooseAction(attackStateA, .p1).toJson(),
        tactical.chooseAction(attackStateB, .p1).toJson(),
      );

      // Verify zero-cheating during .counter step as well.
      final counterStateA = attackStateA.copyWith(
        p1: attackStateA.p1.copyWith(
          hand: [
            CardInstance(instanceId: 'p1_c1k', cardId: 'EX01-037'),
            CardInstance(instanceId: 'p1_c2k', cardId: 'EX01-038'),
          ],
        ),
        battle: const ActiveBattle(
          attackerSeat: .p2,
          attackerInstanceId: 'p2_atk',
          defenderSeat: .p1,
          targetInstanceId: 'p1_leader',
          step: .counter,
        ),
      );
      final counterStateB = counterStateA.copyWith(p2: attackStateB.p2);
      expect(
        tactical.chooseAction(counterStateA, .p1).toJson(),
        tactical.chooseAction(counterStateB, .p1).toJson(),
      );
    });

    test('tactical lookahead handles EX02 DrawThenTrashEffect safely', () {
      final merged = buildDefaultCorsairCatalog();
      final mergedEngine = GameEngine(merged);
      final tactical = SoloBot(merged, difficulty: .tactical);
      final base = mergedEngine
          .createMatch(
            matchId: 'ex02-draw-trash',
            p1Deck: buildEx02StarterDeck(),
            p2Deck: buildStarterDeck(.blue),
            seed: 2026,
          )
          .valueOrNull!;
      final state = base.copyWith(
        turnNumber: 5,
        activePlayer: .p1,
        phase: .main,
        clearPrompt: true,
        p1: base.p1.copyWith(
          leader: CardInstance(instanceId: 'p1_leader', cardId: 'EX02-001'),
          life: base.p1.life.take(3).toList(),
          activeEnergy: 0,
          restedEnergy: 5,
          energyDeck: 5,
          hand: [CardInstance(instanceId: 'p1_h0', cardId: 'EX01-002')],
        ),
        p2: base.p2.copyWith(
          characters: const [],
          life: base.p2.life.take(3).toList(),
        ),
      );

      final action = tactical.chooseAction(state, .p1);
      final res = mergedEngine.applyAction(state, .p1, action);
      expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
      expect(action, isA<DeclareAttackAction>());
    });
  });

  group('Tactical vs Novice mini-series', () {
    test('tactical wins more games than novice over 6 fixed-seed matches', () {
      final tactical = SoloBot(catalog, difficulty: .tactical);
      final novice = SoloBot(catalog, difficulty: .novice);
      const fixtures = [
        (CardColor.red, CardColor.green, 101),
        (CardColor.blue, CardColor.purple, 202),
        (CardColor.black, CardColor.yellow, 303),
        (CardColor.green, CardColor.red, 404),
        (CardColor.purple, CardColor.blue, 505),
        (CardColor.yellow, CardColor.black, 606),
      ];

      final sw = Stopwatch()..start();
      var tacticalWins = 0;
      var noviceWins = 0;
      for (var i = 0; i < fixtures.length; i++) {
        final (c1, c2, seed) = fixtures[i];
        final tacticalSeat = i.isEven ? PlayerSeat.p1 : PlayerSeat.p2;
        GameState? finalState;
        playMatch(
          p1Bot: tacticalSeat == .p1 ? tactical : novice,
          p2Bot: tacticalSeat == .p2 ? tactical : novice,
          p1Color: c1,
          p2Color: c2,
          seed: seed,
          onFinalState: (s) => finalState = s,
        );
        if (finalState!.winner == tacticalSeat) {
          tacticalWins++;
        } else {
          noviceWins++;
        }
      }
      sw.stop();

      expect(
        tacticalWins,
        greaterThan(noviceWins),
        reason: 'Expected tactical ($tacticalWins) > novice ($noviceWins).',
      );
      expect(
        sw.elapsedMilliseconds,
        lessThan(5000),
        reason: '6-game series took ${sw.elapsedMilliseconds}ms (>5000ms).',
      );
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

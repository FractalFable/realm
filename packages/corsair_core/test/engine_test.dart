import 'package:corsair_core/src/ability.dart';
import 'package:corsair_core/src/card_catalog.dart';
import 'package:corsair_core/src/deck.dart';
import 'package:corsair_core/src/game_engine.dart';
import 'package:corsair_core/src/game_rules.dart';
import 'package:corsair_core/src/game_state.dart';
import 'package:corsair_core/src/match_rules.dart';
import 'package:test/test.dart';

CardCatalog _buildTestCatalog() {
  final cards = <CardDefinition>[
    // Leaders
    CardDefinition(
      id: 'L-5',
      name: 'Five-Life Captain',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 5,
      abilities: const [
        CardAbility(
          id: 'leader_boost',
          trigger: .activateMain,
          oncePerTurn: true,
          effects: [
            ModifyPowerEffect(
              target: TargetFilter(owner: .self, zone: .leader),
              delta: 1000,
              duration: .thisTurn,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'L-4',
      name: 'Four-Life Captain',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 4,
    ),
    // Vanilla Characters (also used to fill 50-card test decks)
    CardDefinition(
      id: 'C-VAN1',
      name: 'Crew Member',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      counter: 1000,
      traits: const ['Crew'],
    ),
    CardDefinition(
      id: 'C-VAN2',
      name: 'Quartermaster',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      counter: 2000,
      traits: const ['Crew'],
    ),
    CardDefinition(
      id: 'C-VAN3',
      name: 'Vanguard',
      type: .character,
      colors: const {.red},
      cost: 3,
      power: 5000,
      traits: const ['Fleet'],
    ),
    CardDefinition(
      id: 'C-BIG5',
      name: 'Dreadnought',
      type: .character,
      colors: const {.red},
      cost: 5,
      power: 7000,
      traits: const ['Fleet'],
    ),
    for (var i = 1; i <= 10; i++)
      CardDefinition(
        id: 'C-FILL$i',
        name: 'Filler $i',
        type: .character,
        colors: const {.red},
        cost: 1,
        power: 2000,
        counter: 1000,
        traits: const ['Fleet'],
      ),
    // Keyword Characters
    CardDefinition(
      id: 'C-RUSH',
      name: 'Swift Striker',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 5000,
      keywords: const {.rush},
    ),
    CardDefinition(
      id: 'C-BLK',
      name: 'Shield Guard',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      keywords: const {.blocker},
    ),
    CardDefinition(
      id: 'C-BLK-BIG',
      name: 'Iron Wall',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 6000,
      keywords: const {.blocker},
    ),
    CardDefinition(
      id: 'C-DBL',
      name: 'Twin Blade',
      type: .character,
      colors: const {.red},
      cost: 3,
      power: 6000,
      keywords: const {.doubleAttack},
    ),
    CardDefinition(
      id: 'C-BAN',
      name: 'Void Cannon',
      type: .character,
      colors: const {.red},
      cost: 3,
      power: 6000,
      keywords: const {.banish},
    ),
    // Triggered & Declarative Ability Characters
    CardDefinition(
      id: 'C-ONKO',
      name: 'Martyr Scout',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      abilities: const [
        CardAbility(
          id: 'onko_draw',
          trigger: .onKO,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-OPT',
      name: 'Tactician',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      abilities: const [
        CardAbility(
          id: 'opt_draw',
          trigger: .activateMain,
          oncePerTurn: true,
          costs: [RestSelfCost()],
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-SEARCH',
      name: 'Crew Recruiter',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      abilities: const [
        CardAbility(
          id: 'search_crew',
          trigger: .onPlay,
          effects: [
            SearchTopDeckEffect(
              lookCount: 3,
              filter: TargetFilter(
                owner: .self,
                zone: .deckTop,
                requiredTrait: 'Crew',
              ),
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-KO',
      name: 'Sharpshooter',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      abilities: const [
        CardAbility(
          id: 'ko_cost3',
          trigger: .onPlay,
          effects: [
            KoTargetEffect(
              target: TargetFilter(
                owner: .opponent,
                zone: .character,
                maxCost: 3,
              ),
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-MODCOST',
      name: 'Saboteur',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      abilities: const [
        CardAbility(
          id: 'minus_cost2',
          trigger: .onPlay,
          effects: [
            ModifyCostEffect(
              target: TargetFilter(owner: .opponent, zone: .character),
              delta: -2,
              duration: .thisTurn,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-RETENERGY',
      name: 'Fuel Burner',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 3000,
      abilities: const [
        CardAbility(
          id: 'return_energy_draw',
          trigger: .activateMain,
          oncePerTurn: true,
          costs: [ReturnEnergyCost(2)],
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-ADDENERGY-A',
      name: 'Active Rigger',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      abilities: const [
        CardAbility(
          id: 'add_active_energy',
          trigger: .onPlay,
          effects: [AddEnergyEffect(count: 1, active: true)],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-ADDENERGY-R',
      name: 'Rested Rigger',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      abilities: const [
        CardAbility(
          id: 'add_rested_energy',
          trigger: .onPlay,
          effects: [AddEnergyEffect(count: 1, active: false)],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-BOUNCE',
      name: 'Gale Mage',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      abilities: const [
        CardAbility(
          id: 'bounce_opp',
          trigger: .onPlay,
          effects: [
            BounceToHandEffect(
              target: TargetFilter(
                owner: .opponent,
                zone: .character,
                maxCost: 5,
              ),
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'C-BOTTOM',
      name: 'Whirlpool',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      abilities: const [
        CardAbility(
          id: 'bottom_opp',
          trigger: .onPlay,
          effects: [
            BottomDeckEffect(
              target: TargetFilter(
                owner: .opponent,
                zone: .character,
                maxCost: 5,
              ),
            ),
          ],
        ),
      ],
    ),
    // Events
    CardDefinition(
      id: 'E-CTR',
      name: 'Guard Parry',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'counter_plus4k',
          trigger: .counter,
          effects: [
            ModifyPowerEffect(
              target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
              delta: 4000,
              duration: .thisBattle,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'E-TRIG',
      name: 'Lucky Tide',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'main_draw',
          trigger: .onPlay,
          effects: [DrawCardsEffect(1)],
        ),
        CardAbility(
          id: 'trig_draw',
          trigger: .lifeTrigger,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    // Stages
    CardDefinition(
      id: 'S-ONE',
      name: 'Home Port',
      type: .stage,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'stage_boost',
          trigger: .activateMain,
          oncePerTurn: true,
          costs: [RestSelfCost()],
          effects: [
            ModifyPowerEffect(
              target: TargetFilter(owner: .self, zone: .leader),
              delta: 1000,
              duration: .thisTurn,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'S-TWO',
      name: 'Grand Shipyard',
      type: .stage,
      colors: const {.red},
      cost: 1,
    ),
  ];

  return CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'engine-test-pack',
      name: 'Engine Test Pack',
      version: '1.0.0',
      cards: cards,
    ),
  );
}

DeckList _makeValidDeck({String leaderId = 'L-5'}) => DeckList(
  name: 'Test Deck',
  leaderId: leaderId,
  mainDeck: [
    const DeckEntry(cardId: 'C-VAN1', count: 4),
    const DeckEntry(cardId: 'C-VAN2', count: 4),
    const DeckEntry(cardId: 'C-VAN3', count: 2),
    for (var i = 1; i <= 10; i++) DeckEntry(cardId: 'C-FILL$i', count: 4),
  ],
);

GameState _ok(EngineResult<GameState> result) {
  expect(
    result.isOk,
    isTrue,
    reason: 'Unexpected error: ${result.errorOrNull}',
  );
  return result.valueOrNull!;
}

RuleError _err(EngineResult<GameState> result) {
  expect(result.isOk, isFalse, reason: 'Expected EngineErr but got EngineOk');
  return result.errorOrNull!;
}

GameState _startMatchAtTurn1(
  GameEngine engine, {
  String p1Leader = 'L-5',
  String p2Leader = 'L-5',
  int seed = 7,
  bool deciderGoesFirst = true,
}) {
  var state = _ok(
    engine.createMatch(
      matchId: 'match-1',
      p1Deck: _makeValidDeck(leaderId: p1Leader),
      p2Deck: _makeValidDeck(leaderId: p2Leader),
      seed: seed,
    ),
  );
  final decider = (state.pendingPrompt! as ChooseTurnOrderPrompt).player;
  state = _ok(
    engine.applyAction(
      state,
      decider,
      ChooseTurnOrderAction(goFirst: deciderGoesFirst),
    ),
  );
  final first = state.firstPlayer;
  state = _ok(
    engine.applyAction(state, first, const MulliganAction(keepHand: true)),
  );
  state = _ok(
    engine.applyAction(
      state,
      first.opponent,
      const MulliganAction(keepHand: true),
    ),
  );
  return state;
}

/// Builds a controlled Turn 3 Main Phase state with P1 as active player.
GameState _buildScenarioState({
  int turnNumber = 3,
  PlayerSeat activePlayer = .p1,
  CardInstance? p1Leader,
  CardInstance? p2Leader,
  List<CardInstance> p1Chars = const [],
  List<CardInstance> p2Chars = const [],
  CardInstance? p1Stage,
  CardInstance? p2Stage,
  int p1ActiveEnergy = 6,
  int p1RestedEnergy = 0,
  int p2ActiveEnergy = 6,
  int p2RestedEnergy = 0,
  List<CardInstance>? p1Hand,
  List<CardInstance>? p2Hand,
  List<CardInstance>? p1Life,
  List<CardInstance>? p2Life,
  List<CardInstance>? p1Deck,
  List<CardInstance>? p2Deck,
}) {
  final l1 = p1Leader ?? CardInstance(instanceId: 'p1_leader', cardId: 'L-5');
  final l2 = p2Leader ?? CardInstance(instanceId: 'p2_leader', cardId: 'L-5');
  final p1Attached =
      l1.attachedEnergy + p1Chars.fold<int>(0, (s, c) => s + c.attachedEnergy);
  final p2Attached =
      l2.attachedEnergy + p2Chars.fold<int>(0, (s, c) => s + c.attachedEnergy);
  final p1EnergyDeck =
      GameRules.builtIn.maxEnergy -
      p1ActiveEnergy -
      p1RestedEnergy -
      p1Attached;
  final p2EnergyDeck =
      GameRules.builtIn.maxEnergy -
      p2ActiveEnergy -
      p2RestedEnergy -
      p2Attached;

  return GameState(
    matchId: 'scenario',
    turnNumber: turnNumber,
    firstPlayer: .p1,
    activePlayer: activePlayer,
    phase: .main,
    p1: PlayerBoardState(
      seat: .p1,
      leader: l1,
      characters: p1Chars,
      stage: p1Stage,
      activeEnergy: p1ActiveEnergy,
      restedEnergy: p1RestedEnergy,
      energyDeck: p1EnergyDeck,
      deck:
          p1Deck ??
          [
            for (var i = 0; i < 10; i++)
              CardInstance(instanceId: 'p1_d$i', cardId: 'C-VAN1'),
          ],
      hand: p1Hand ?? const [],
      life:
          p1Life ??
          [
            for (var i = 0; i < 3; i++)
              CardInstance(instanceId: 'p1_life$i', cardId: 'C-VAN1'),
          ],
      trash: const [],
    ),
    p2: PlayerBoardState(
      seat: .p2,
      leader: l2,
      characters: p2Chars,
      stage: p2Stage,
      activeEnergy: p2ActiveEnergy,
      restedEnergy: p2RestedEnergy,
      energyDeck: p2EnergyDeck,
      deck:
          p2Deck ??
          [
            for (var i = 0; i < 10; i++)
              CardInstance(instanceId: 'p2_d$i', cardId: 'C-VAN1'),
          ],
      hand: p2Hand ?? const [],
      life:
          p2Life ??
          [
            for (var i = 0; i < 3; i++)
              CardInstance(instanceId: 'p2_life$i', cardId: 'C-VAN1'),
          ],
      trash: const [],
    ),
    rngState: 12345,
    sequence: 10,
  );
}

void main() {
  late CardCatalog catalog;
  late GameEngine engine;

  setUp(() {
    catalog = _buildTestCatalog();
    engine = GameEngine(catalog);
  });

  group('1. Setup: turn order, opening 5, mulligan, initial Life', () {
    test('rejects invalid decks in createMatch', () {
      final invalidDeck = DeckList(
        name: 'Too Small',
        leaderId: 'L-5',
        mainDeck: const [DeckEntry(cardId: 'C-VAN1', count: 4)],
      );
      final err = _err(
        engine.createMatch(
          matchId: 'bad',
          p1Deck: invalidDeck,
          p2Deck: _makeValidDeck(),
          seed: 1,
        ),
      );
      expect(err.code, equals(RuleErrorCode.invalidDeck));
    });

    test('turn order choice, 5-card draw, ordered mulligan, and Life deal', () {
      var state = _ok(
        engine.createMatch(
          matchId: 'setup-1',
          p1Deck: _makeValidDeck(),
          p2Deck: _makeValidDeck(leaderId: 'L-4'),
          seed: 42,
        ),
      );

      expect(state.phase, equals(TurnPhase.chooseTurnOrder));
      expect(state.pendingPrompt, isA<ChooseTurnOrderPrompt>());
      final decider = (state.pendingPrompt! as ChooseTurnOrderPrompt).player;

      // Non-decider cannot choose turn order.
      final wrongSeatErr = _err(
        engine.applyAction(
          state,
          decider.opponent,
          const ChooseTurnOrderAction(goFirst: true),
        ),
      );
      expect(wrongSeatErr.code, equals(RuleErrorCode.notYourTurn));

      // Decider chooses to go SECOND -> opponent becomes firstPlayer.
      state = _ok(
        engine.applyAction(
          state,
          decider,
          const ChooseTurnOrderAction(goFirst: false),
        ),
      );
      final first = decider.opponent;
      final second = decider;
      expect(state.firstPlayer, equals(first));
      expect(state.phase, equals(TurnPhase.mulligan));
      expect(state.boardOf(first).hand.length, equals(5));
      expect(state.boardOf(second).hand.length, equals(5));
      expect(state.boardOf(first).deck.length, equals(45));
      expect(state.boardOf(second).deck.length, equals(45));
      expect(state.boardOf(first).life, isEmpty);
      expect(state.boardOf(second).life, isEmpty);

      // First player is prompted to mulligan first.
      expect(state.pendingPrompt, isA<MulliganPrompt>());
      expect(state.pendingPrompt!.player, equals(first));
      expect(
        _err(
          engine.applyAction(
            state,
            second,
            const MulliganAction(keepHand: true),
          ),
        ).code,
        equals(RuleErrorCode.notYourTurn),
      );

      // First player mulligans (redraws 5); second player keeps hand.
      final firstOldHand = state
          .boardOf(first)
          .hand
          .map((c) => c.instanceId)
          .toList();
      final secondOldHand = state
          .boardOf(second)
          .hand
          .map((c) => c.instanceId)
          .toList();

      state = _ok(
        engine.applyAction(state, first, const MulliganAction(keepHand: false)),
      );
      expect(state.boardOf(first).hand.length, equals(5));
      expect(state.boardOf(first).deck.length, equals(45));
      expect(
        state.boardOf(first).hand.map((c) => c.instanceId).toList(),
        isNot(equals(firstOldHand)),
      );
      expect(state.pendingPrompt, isA<MulliganPrompt>());
      expect(state.pendingPrompt!.player, equals(second));

      // Second player keeps hand -> Life dealt equal to each Leader's life.
      state = _ok(
        engine.applyAction(state, second, const MulliganAction(keepHand: true)),
      );
      expect(state.pendingPrompt, isNull);
      expect(state.phase, equals(TurnPhase.main));
      expect(state.turnNumber, equals(1));
      expect(state.activePlayer, equals(first));
      expect(
        state.boardOf(second).hand.map((c) => c.instanceId).toList(),
        equals(secondOldHand),
      );

      // P1 has L-5 (5 life -> 5 life, 40 deck); P2 has L-4 (4 life -> 4 life, 41 deck).
      expect(state.p1.life.length, equals(5));
      expect(state.p1.deck.length, equals(40));
      expect(state.p2.life.length, equals(4));
      expect(state.p2.deck.length, equals(41));
    });
  });

  group('2. Turn 1, Turn 2, and Turn 3 rules', () {
    test('Turn 1 skips Draw, +1 Energy, no attacks; Turn 2 draws 1, +2 Energy, '
        'no attacks; Turn 3 allows attacks', () {
      var state = _startMatchAtTurn1(engine);
      final first = state.firstPlayer;
      final second = first.opponent;

      // Turn 1 (first player)
      expect(state.turnNumber, equals(1));
      expect(state.activePlayer, equals(first));
      expect(state.boardOf(first).hand.length, equals(5));
      expect(state.boardOf(first).activeEnergy, equals(1));
      expect(state.boardOf(first).energyDeck, equals(9));
      expect(state.boardOf(first).totalEnergy, equals(10));

      final t1AttackErr = _err(
        engine.applyAction(
          state,
          first,
          DeclareAttackAction(
            attackerInstanceId: state.boardOf(first).leader.instanceId,
            targetInstanceId: state.boardOf(second).leader.instanceId,
          ),
        ),
      );
      expect(t1AttackErr.code, equals(RuleErrorCode.cannotAttackNow));
      expect(
        engine.legalActions(state, first).whereType<DeclareAttackAction>(),
        isEmpty,
      );

      // End Turn 1 -> Turn 2 (second player)
      state = _ok(engine.applyAction(state, first, const EndMainPhaseAction()));
      expect(state.turnNumber, equals(2));
      expect(state.activePlayer, equals(second));
      expect(state.boardOf(second).hand.length, equals(6));
      expect(state.boardOf(second).activeEnergy, equals(2));
      expect(state.boardOf(second).energyDeck, equals(8));
      expect(state.boardOf(second).totalEnergy, equals(10));

      final t2AttackErr = _err(
        engine.applyAction(
          state,
          second,
          DeclareAttackAction(
            attackerInstanceId: state.boardOf(second).leader.instanceId,
            targetInstanceId: state.boardOf(first).leader.instanceId,
          ),
        ),
      );
      expect(t2AttackErr.code, equals(RuleErrorCode.cannotAttackNow));
      expect(
        engine.legalActions(state, second).whereType<DeclareAttackAction>(),
        isEmpty,
      );

      // End Turn 2 -> Turn 3 (first player)
      state = _ok(
        engine.applyAction(state, second, const EndMainPhaseAction()),
      );
      expect(state.turnNumber, equals(3));
      expect(state.activePlayer, equals(first));
      expect(state.boardOf(first).hand.length, equals(6));
      expect(state.boardOf(first).activeEnergy, equals(3));
      expect(state.boardOf(first).energyDeck, equals(7));

      // Turn 3 allows attacks.
      state = _ok(
        engine.applyAction(
          state,
          first,
          DeclareAttackAction(
            attackerInstanceId: state.boardOf(first).leader.instanceId,
            targetInstanceId: state.boardOf(second).leader.instanceId,
          ),
        ),
      );
      expect(state.battle, isNotNull);
      expect(state.boardOf(first).leader.rested, isTrue);
    });
  });

  group('3. Refresh Phase', () {
    test('returns attached Energy active, untaps Leader/Characters/Stage, and '
        'resets once-per-turn flags', () {
      final char = CardInstance(
        instanceId: 'p1_opt',
        cardId: 'C-OPT',
        turnPlayed: 1,
      );
      final stage = CardInstance(
        instanceId: 'p1_stage',
        cardId: 'S-ONE',
        turnPlayed: 1,
      );
      var state = _buildScenarioState(
        p1Chars: [char],
        p1Stage: stage,
        p1ActiveEnergy: 4,
        p1RestedEnergy: 2,
      );

      // Attach Energy to Leader and Character, activate OPT abilities on Leader,
      // Character (also rests itself), and Stage (also rests itself).
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const AttachEnergyAction(targetInstanceId: 'p1_leader', amount: 2),
        ),
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const AttachEnergyAction(targetInstanceId: 'p1_opt'),
        ),
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_leader',
            abilityId: 'leader_boost',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_opt',
            abilityId: 'opt_draw',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_stage',
            abilityId: 'stage_boost',
          ),
        ),
      );

      // Re-activating once-per-turn ability on same turn is rejected.
      final reuseErr = _err(
        engine.applyAction(
          state,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_leader',
            abilityId: 'leader_boost',
          ),
        ),
      );
      expect(reuseErr.code, equals(RuleErrorCode.abilityUnavailable));

      // Attack with Leader so Leader is also rested.
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_leader',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );
      expect(state.p1.leader.rested, isTrue);
      expect(state.p1.characters.first.rested, isTrue);
      expect(state.p1.stage!.rested, isTrue);

      // Pass P1 turn -> P2 turn -> P1 Refresh Phase!
      state = _ok(engine.applyAction(state, .p1, const EndMainPhaseAction()));
      state = _ok(engine.applyAction(state, .p2, const EndMainPhaseAction()));

      // All 6 prior Energy (1 active + 2 rested + 3 attached) untap, plus +2 Energy = 8 active.
      expect(state.activePlayer, equals(PlayerSeat.p1));
      expect(state.p1.activeEnergy, equals(8));
      expect(state.p1.restedEnergy, equals(0));
      expect(state.p1.energyDeck, equals(2));
      expect(state.p1.totalEnergy, equals(10));
      expect(state.p1.leader.attachedEnergy, equals(0));
      expect(state.p1.leader.rested, isFalse);
      expect(state.p1.leader.usedOncePerTurnAbilityIds, isEmpty);
      expect(state.p1.characters.first.attachedEnergy, equals(0));
      expect(state.p1.characters.first.rested, isFalse);
      expect(state.p1.characters.first.usedOncePerTurnAbilityIds, isEmpty);
      expect(state.p1.stage!.rested, isFalse);
      expect(state.p1.stage!.usedOncePerTurnAbilityIds, isEmpty);

      // Once-per-turn abilities can be activated again on the new turn.
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_leader',
            abilityId: 'leader_boost',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_opt',
            abilityId: 'opt_draw',
          ),
        ),
      );
      expect(
        state.p1.leader.usedOncePerTurnAbilityIds,
        contains('leader_boost'),
      );
      expect(
        state.p1.characters.first.usedOncePerTurnAbilityIds,
        contains('opt_draw'),
      );
    });
  });

  group('4. Attached Energy power bonus', () {
    test('+1000 per Energy ONLY during owner turn, +0 during opponent turn', () {
      var state = _buildScenarioState(
        p1Leader: CardInstance(
          instanceId: 'p1_leader',
          cardId: 'L-5',
          attachedEnergy: 2,
        ),
        p2Leader: CardInstance(
          instanceId: 'p2_leader',
          cardId: 'L-5',
          attachedEnergy: 3,
        ),
        p1ActiveEnergy: 4,
        p2ActiveEnergy: 3,
      );

      // P1's turn: P1 Leader (5000 + 2000 = 7000), P2 Leader (5000 + 0 = 5000).
      expect(state.effectivePower(.p1, state.p1.leader, catalog), equals(7000));
      expect(state.effectivePower(.p2, state.p2.leader, catalog), equals(5000));

      // P1 attacks P2 Leader with a 5000-power Character (no Energy attached):
      // succeeds because P2's 3 attached Energy grant +0 on P1's turn.
      state = _buildScenarioState(
        p1Chars: [
          CardInstance(instanceId: 'p1_v3', cardId: 'C-VAN3', turnPlayed: 1),
        ],
        p2Leader: CardInstance(
          instanceId: 'p2_leader',
          cardId: 'L-5',
          attachedEnergy: 3,
        ),
        p2ActiveEnergy: 3,
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_v3',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );
      expect(state.p2.life.length, equals(2));

      // Verify on P2's turn: P2's attached Energy grants +1000 each, P1's grants +0.
      final p2Turn = _buildScenarioState(
        turnNumber: 4,
        activePlayer: .p2,
        p1Leader: CardInstance(
          instanceId: 'p1_leader',
          cardId: 'L-5',
          attachedEnergy: 2,
        ),
        p2Leader: CardInstance(
          instanceId: 'p2_leader',
          cardId: 'L-5',
          attachedEnergy: 3,
        ),
        p1ActiveEnergy: 4,
        p2ActiveEnergy: 3,
      );
      expect(
        p2Turn.effectivePower(.p1, p2Turn.p1.leader, catalog),
        equals(5000),
      );
      expect(
        p2Turn.effectivePower(.p2, p2Turn.p2.leader, catalog),
        equals(8000),
      );
    });
  });

  group('5. Summoning sickness vs [Rush]', () {
    test('normal Character cannot attack turn played, can attack next turn; '
        '[Rush] Character can attack immediately', () {
      final normalCard = CardInstance(instanceId: 'h_van', cardId: 'C-VAN3');
      final rushCard = CardInstance(instanceId: 'h_rush', cardId: 'C-RUSH');
      var state = _buildScenarioState(p1Hand: [normalCard, rushCard]);

      // Play normal Character and [Rush] Character on Turn 3.
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_van'),
        ),
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_rush'),
        ),
      );

      // Normal Character suffers summoning sickness.
      final sickErr = _err(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'h_van',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      expect(sickErr.code, equals(RuleErrorCode.cannotAttackNow));

      // [Rush] Character attacks immediately on the turn it was played.
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'h_rush',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );
      expect(state.p2.life.length, equals(2));

      // Advance to P1's next turn (Turn 5) -> normal Character can now attack.
      state = _ok(engine.applyAction(state, .p1, const EndMainPhaseAction()));
      state = _ok(engine.applyAction(state, .p2, const EndMainPhaseAction()));
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'h_van',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      expect(state.battle?.attackerInstanceId, equals('h_van'));
    });
  });

  group('6. 5-Character overflow rule', () {
    test(
      'playing 6th Character requires trashCharacterInstanceId, trashes '
      'chosen Character, returns attached Energy rested, and skips [On K.O.]',
      () {
        final boardChars = [
          CardInstance(
            instanceId: 'c1',
            cardId: 'C-ONKO',
            attachedEnergy: 2,
            rested: true,
            turnPlayed: 1,
          ),
          for (var i = 2; i <= 5; i++)
            CardInstance(instanceId: 'c$i', cardId: 'C-VAN1', turnPlayed: 1),
        ];
        final sixthCard = CardInstance(instanceId: 'c6', cardId: 'C-VAN2');
        var state = _buildScenarioState(
          p1Chars: boardChars,
          p1ActiveEnergy: 4,
          p1RestedEnergy: 1,
          p1Hand: [sixthCard],
        );
        final initialDeckSize = state.p1.deck.length;

        // Without trashCharacterInstanceId -> RuleErrorCode.boardFull.
        final fullErr = _err(
          engine.applyAction(
            state,
            .p1,
            const PlayCardAction(handInstanceId: 'c6'),
          ),
        );
        expect(fullErr.code, equals(RuleErrorCode.boardFull));

        // With trashCharacterInstanceId -> trashes c1, returns its 2 Energy rested.
        state = _ok(
          engine.applyAction(
            state,
            .p1,
            const PlayCardAction(
              handInstanceId: 'c6',
              trashCharacterInstanceId: 'c1',
            ),
          ),
        );
        expect(state.p1.characters.length, equals(5));
        expect(state.p1.characters.any((c) => c.instanceId == 'c1'), isFalse);
        expect(state.p1.characters.any((c) => c.instanceId == 'c6'), isTrue);
        expect(state.p1.trash.length, equals(1));
        expect(state.p1.trash.first.instanceId, equals('c1'));
        expect(state.p1.trash.first.attachedEnergy, equals(0));
        expect(state.p1.trash.first.rested, isFalse);

        // Active Energy: 4 - 2 (cost of C-VAN2) = 2.
        // Rested Energy: 1 (existing) + 2 (cost) + 2 (returned from c1) = 5.
        expect(state.p1.activeEnergy, equals(2));
        expect(state.p1.restedEnergy, equals(5));
        expect(state.p1.totalEnergy, equals(10));

        // Overflow trashing is NOT a K.O., so C-ONKO's [On K.O.] did NOT draw.
        expect(state.p1.deck.length, equals(initialDeckSize));
        expect(state.p1.hand, isEmpty);
      },
    );

    test(
      'rejects trashCharacterInstanceId when board has fewer than 5 Characters',
      () {
        final state = _buildScenarioState(
          p1Chars: [
            CardInstance(instanceId: 'c1', cardId: 'C-VAN1', turnPlayed: 1),
          ],
          p1Hand: [CardInstance(instanceId: 'c2', cardId: 'C-VAN1')],
        );
        final err = _err(
          engine.applyAction(
            state,
            .p1,
            const PlayCardAction(
              handInstanceId: 'c2',
              trashCharacterInstanceId: 'c1',
            ),
          ),
        );
        expect(err.code, equals(RuleErrorCode.invalidTarget));
      },
    );
  });

  group('7. Stage replacement', () {
    test('playing a 2nd Stage trashes the previous Stage', () {
      var state = _buildScenarioState(
        p1Stage: CardInstance(
          instanceId: 's1',
          cardId: 'S-ONE',
          rested: true,
          turnPlayed: 1,
        ),
        p1Hand: [CardInstance(instanceId: 's2', cardId: 'S-TWO')],
      );

      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 's2'),
        ),
      );
      expect(state.p1.stage?.instanceId, equals('s2'));
      expect(state.p1.stage?.rested, isFalse);
      expect(state.p1.trash.map((c) => c.instanceId), equals(['s1']));
      expect(state.p1.trash.first.rested, isFalse);
    });
  });

  group('8. Battle steps', () {
    test(
      'rejects attacking active Character; allows attacking rested Character',
      () {
        final state = _buildScenarioState(
          p2Chars: [
            CardInstance(
              instanceId: 'p2_active',
              cardId: 'C-VAN1',
              turnPlayed: 2,
            ),
            CardInstance(
              instanceId: 'p2_rested',
              cardId: 'C-VAN1',
              rested: true,
              turnPlayed: 2,
            ),
          ],
        );

        final activeErr = _err(
          engine.applyAction(
            state,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'p1_leader',
              targetInstanceId: 'p2_active',
            ),
          ),
        );
        expect(activeErr.code, equals(RuleErrorCode.invalidAttackTarget));

        final afterDeclare = _ok(
          engine.applyAction(
            state,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'p1_leader',
              targetInstanceId: 'p2_rested',
            ),
          ),
        );
        expect(afterDeclare.battle?.targetInstanceId, equals('p2_rested'));
        expect(afterDeclare.battle?.step, equals(BattleStep.counter));
      },
    );

    test('[Blocker] redirects attack target and rejects invalid blockers', () {
      var state = _buildScenarioState(
        p2Chars: [
          CardInstance(
            instanceId: 'p2_blk',
            cardId: 'C-BLK-BIG',
            turnPlayed: 2,
          ),
          CardInstance(
            instanceId: 'p2_nonblk',
            cardId: 'C-VAN1',
            turnPlayed: 2,
          ),
        ],
      );

      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_leader',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      expect(state.battle?.step, equals(BattleStep.block));

      // Non-blocker is rejected.
      final invalidErr = _err(
        engine.applyAction(
          state,
          .p2,
          const DeclareBlockerAction(blockerInstanceId: 'p2_nonblk'),
        ),
      );
      expect(invalidErr.code, equals(RuleErrorCode.invalidBlocker));

      // Eligible [Blocker] redirects target and rests itself.
      state = _ok(
        engine.applyAction(
          state,
          .p2,
          const DeclareBlockerAction(blockerInstanceId: 'p2_blk'),
        ),
      );
      expect(state.battle?.targetInstanceId, equals('p2_blk'));
      expect(state.battle?.blockerUsed, isTrue);
      expect(state.battle?.step, equals(BattleStep.counter));
      expect(
        state.p2.characters.firstWhere((c) => c.instanceId == 'p2_blk').rested,
        isTrue,
      );

      // Attacker (5000) < Blocker (6000) -> attack fails, Blocker survives, Life untouched.
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );
      expect(state.battle, isNull);
      expect(state.p2.life.length, equals(3));
      expect(state.p2.characters.any((c) => c.instanceId == 'p2_blk'), isTrue);
    });

    test('Character Counter (+1000/+2000) and [Counter] Event defend attack '
        'and clean up thisBattle modifiers', () {
      // Attacker is 7000 (5000 Leader + 2 Energy); Defender Leader is 5000.
      // Defender plays +1000 Character Counter, +2000 Character Counter? Wait:
      // +1000 + +2000 = 8000 > 7000! Let's also test [Counter] Event (+4000)
      // against a 9000 attack!
      var state = _buildScenarioState(
        p1Leader: CardInstance(
          instanceId: 'p1_leader',
          cardId: 'L-5',
          attachedEnergy: 5,
        ),
        p1ActiveEnergy: 1,
        p2ActiveEnergy: 2,
        p2Hand: [
          CardInstance(instanceId: 'ctr_1k', cardId: 'C-VAN1'),
          CardInstance(instanceId: 'ctr_2k', cardId: 'C-VAN2'),
          CardInstance(instanceId: 'ctr_0k', cardId: 'C-VAN3'),
          CardInstance(instanceId: 'ctr_ev', cardId: 'E-CTR'),
        ],
      );

      // P1 attacks with 10000 power (5000 + 5 Energy).
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_leader',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      expect(state.battle?.step, equals(BattleStep.counter));

      // Character with 0 counter is rejected.
      final zeroCtrErr = _err(
        engine.applyAction(
          state,
          .p2,
          const PlayCounterCardAction(handInstanceId: 'ctr_0k'),
        ),
      );
      expect(zeroCtrErr.code, equals(RuleErrorCode.invalidCounter));

      // Play +1000 Character Counter -> Defender Leader becomes 6000.
      state = _ok(
        engine.applyAction(
          state,
          .p2,
          const PlayCounterCardAction(handInstanceId: 'ctr_1k'),
        ),
      );
      expect(state.effectivePower(.p2, state.p2.leader, catalog), equals(6000));

      // Play +2000 Character Counter -> Defender Leader becomes 8000.
      state = _ok(
        engine.applyAction(
          state,
          .p2,
          const PlayCounterCardAction(handInstanceId: 'ctr_2k'),
        ),
      );
      expect(state.effectivePower(.p2, state.p2.leader, catalog), equals(8000));

      // Play [Counter] Event (+4000, cost 1 Energy) -> Defender Leader becomes 12000.
      state = _ok(
        engine.applyAction(
          state,
          .p2,
          const PlayCounterCardAction(handInstanceId: 'ctr_ev'),
        ),
      );
      expect(state.p2.activeEnergy, equals(1));
      expect(state.p2.restedEnergy, equals(1));
      expect(
        state.effectivePower(.p2, state.p2.leader, catalog),
        equals(12000),
      );

      // Pass Counter Step -> 10000 < 12000 so attack fails; Life untouched;
      // thisBattle power modifier cleaned up.
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );
      expect(state.battle, isNull);
      expect(state.p2.life.length, equals(3));
      expect(state.powerModifiers, isEmpty);
      expect(state.effectivePower(.p2, state.p2.leader, catalog), equals(5000));
      expect(
        state.p2.trash.map((c) => c.instanceId),
        equals(['ctr_1k', 'ctr_2k', 'ctr_ev']),
      );
    });

    test(
      'Character K.O. returns attached Energy rested and triggers [On K.O.]',
      () {
        var state = _buildScenarioState(
          p2Chars: [
            CardInstance(
              instanceId: 'p2_onko',
              cardId: 'C-ONKO',
              rested: true,
              attachedEnergy: 2,
              turnPlayed: 2,
            ),
          ],
          p2ActiveEnergy: 3,
          p2RestedEnergy: 1,
        );
        final p2HandBefore = state.p2.hand.length;

        state = _ok(
          engine.applyAction(
            state,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'p1_leader',
              targetInstanceId: 'p2_onko',
            ),
          ),
        );
        state = _ok(
          engine.applyAction(state, .p2, const PassCounterStepAction()),
        );

        expect(state.battle, isNull);
        expect(state.p2.characters, isEmpty);
        expect(state.p2.trash.map((c) => c.instanceId), equals(['p2_onko']));
        expect(state.p2.trash.first.attachedEnergy, equals(0));
        // Rested Energy: 1 (prior) + 2 (returned from K.O.'d char) = 3.
        expect(state.p2.restedEnergy, equals(3));
        expect(state.p2.activeEnergy, equals(3));
        expect(state.p2.totalEnergy, equals(10));
        // [On K.O.] drew 1 card for P2.
        expect(state.p2.hand.length, equals(p2HandBefore + 1));
      },
    );
  });

  group('9. Leader damage: [Double Attack], [Banish], [Trigger], 0-Life win', () {
    test('[Double Attack] deals 2 Life hits at 2+ Life, and only 1 hit at 1 '
        'Life without winning', () {
      // Case A: Defender has 3 Life -> drops to 1 Life (+2 cards in hand).
      var state = _buildScenarioState(
        p1Chars: [
          CardInstance(instanceId: 'p1_dbl', cardId: 'C-DBL', turnPlayed: 1),
        ],
        p2Life: [
          CardInstance(instanceId: 'l1', cardId: 'C-VAN1'),
          CardInstance(instanceId: 'l2', cardId: 'C-VAN1'),
          CardInstance(instanceId: 'l3', cardId: 'C-VAN1'),
        ],
      );
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_dbl',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );
      expect(state.isGameOver, isFalse);
      expect(state.p2.life.length, equals(1));
      expect(state.p2.hand.map((c) => c.instanceId), equals(['l1', 'l2']));

      // Case B: Defender has 1 Life -> drops to 0 Life, does NOT win!
      var oneLifeState = _buildScenarioState(
        p1Chars: [
          CardInstance(instanceId: 'p1_dbl', cardId: 'C-DBL', turnPlayed: 1),
        ],
        p2Life: [CardInstance(instanceId: 'last_life', cardId: 'C-VAN1')],
      );
      oneLifeState = _ok(
        engine.applyAction(
          oneLifeState,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_dbl',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      oneLifeState = _ok(
        engine.applyAction(oneLifeState, .p2, const PassCounterStepAction()),
      );
      expect(oneLifeState.isGameOver, isFalse);
      expect(oneLifeState.winner, isNull);
      expect(oneLifeState.p2.life, isEmpty);
      expect(
        oneLifeState.p2.hand.map((c) => c.instanceId),
        equals(['last_life']),
      );
    });

    test('[Banish] sends Life directly to Trash and skips [Trigger]', () {
      var state = _buildScenarioState(
        p1Chars: [
          CardInstance(instanceId: 'p1_ban', cardId: 'C-BAN', turnPlayed: 1),
        ],
        p2Life: [
          CardInstance(instanceId: 'trig_life', cardId: 'E-TRIG'),
          CardInstance(instanceId: 'l2', cardId: 'C-VAN1'),
        ],
      );

      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_ban',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );

      expect(state.pendingPrompt, isNull);
      expect(state.battle, isNull);
      expect(state.p2.life.length, equals(1));
      expect(state.p2.hand, isEmpty);
      expect(state.p2.trash.map((c) => c.instanceId), equals(['trig_life']));
    });

    test('[Trigger] prompt lets defender activate Trigger or add card to hand', () {
      final baseState = _buildScenarioState(
        p1Chars: [
          CardInstance(instanceId: 'p1_dbl', cardId: 'C-DBL', turnPlayed: 1),
        ],
        p2Life: [
          CardInstance(instanceId: 'trig_life', cardId: 'E-TRIG'),
          CardInstance(instanceId: 'second_life', cardId: 'C-VAN1'),
        ],
      );

      var afterAttack = _ok(
        engine.applyAction(
          baseState,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_dbl',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      afterAttack = _ok(
        engine.applyAction(afterAttack, .p2, const PassCounterStepAction()),
      );
      expect(afterAttack.pendingPrompt, isA<LifeTriggerPrompt>());
      final prompt = afterAttack.pendingPrompt! as LifeTriggerPrompt;
      expect(prompt.player, equals(PlayerSeat.p2));
      expect(prompt.lifeCard.instanceId, equals('trig_life'));

      // Branch A: Activate Trigger -> trashes trig_life, draws 1 from deck,
      // then continues 2nd hit of [Double Attack] taking second_life into hand.
      final activated = _ok(
        engine.applyAction(
          afterAttack,
          .p2,
          const ResolveLifeTriggerAction(activateTrigger: true),
        ),
      );
      expect(activated.pendingPrompt, isNull);
      expect(activated.battle, isNull);
      expect(activated.p2.life, isEmpty);
      expect(
        activated.p2.trash.map((c) => c.instanceId),
        equals(['trig_life']),
      );
      // Hand has 1 card drawn by Trigger + second_life from 2nd hit = 2 cards.
      expect(activated.p2.hand.length, equals(2));
      expect(activated.p2.hand.last.instanceId, equals('second_life'));

      // Branch B: Decline Trigger -> adds trig_life to hand, does not trash it,
      // then continues 2nd hit of [Double Attack] taking second_life into hand.
      final declined = _ok(
        engine.applyAction(
          afterAttack,
          .p2,
          const ResolveLifeTriggerAction(activateTrigger: false),
        ),
      );
      expect(declined.pendingPrompt, isNull);
      expect(declined.battle, isNull);
      expect(declined.p2.life, isEmpty);
      expect(declined.p2.trash, isEmpty);
      expect(
        declined.p2.hand.map((c) => c.instanceId),
        equals(['trig_life', 'second_life']),
      );
    });

    test('hitting Leader at 0 Life wins with EndReason.zeroLifeDamage', () {
      var state = _buildScenarioState(p2Life: const []);
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_leader',
            targetInstanceId: 'p2_leader',
          ),
        ),
      );
      state = _ok(
        engine.applyAction(state, .p2, const PassCounterStepAction()),
      );

      expect(state.isGameOver, isTrue);
      expect(state.phase, equals(TurnPhase.gameOver));
      expect(state.winner, equals(PlayerSeat.p1));
      expect(state.endReason, equals(EndReason.zeroLifeDamage));

      final afterErr = _err(
        engine.applyAction(state, .p1, const EndMainPhaseAction()),
      );
      expect(afterErr.code, equals(RuleErrorCode.matchAlreadyOver));
    });
  });

  group('10. Deck-out, Concede, and Declarative Abilities', () {
    test('drawing the last card of deck immediately loses by EndReason.deckOut', () {
      // Deck-out during Draw Phase when starting P2's turn with 1 card in deck.
      final turnDrawState = _buildScenarioState(
        p2Deck: [CardInstance(instanceId: 'p2_last', cardId: 'C-VAN1')],
      );
      final afterTurnEnd = _ok(
        engine.applyAction(turnDrawState, .p1, const EndMainPhaseAction()),
      );
      expect(afterTurnEnd.isGameOver, isTrue);
      expect(afterTurnEnd.winner, equals(PlayerSeat.p1));
      expect(afterTurnEnd.endReason, equals(EndReason.deckOut));
      expect(afterTurnEnd.p2.deck, isEmpty);

      // Deck-out via DrawCardsEffect (playing E-TRIG with 1 card left in deck).
      final effectDrawState = _buildScenarioState(
        p1Hand: [CardInstance(instanceId: 'ev_draw', cardId: 'E-TRIG')],
        p1Deck: [CardInstance(instanceId: 'p1_last', cardId: 'C-VAN1')],
      );
      final afterEvent = _ok(
        engine.applyAction(
          effectDrawState,
          .p1,
          const PlayCardAction(handInstanceId: 'ev_draw'),
        ),
      );
      expect(afterEvent.isGameOver, isTrue);
      expect(afterEvent.winner, equals(PlayerSeat.p2));
      expect(afterEvent.endReason, equals(EndReason.deckOut));
    });

    test('Concede immediately ends match for either seat', () {
      final state = _buildScenarioState();
      // Even non-active player P2 can concede immediately.
      final ended = _ok(engine.applyAction(state, .p2, const ConcedeAction()));
      expect(ended.isGameOver, isTrue);
      expect(ended.winner, equals(PlayerSeat.p1));
      expect(ended.endReason, equals(EndReason.concede));
    });

    test('SearchTopDeckEffect reveals top cards, validates eligibility, and '
        'places rest on deck bottom', () {
      final state = _buildScenarioState(
        p1Hand: [CardInstance(instanceId: 'h_search', cardId: 'C-SEARCH')],
        p1Deck: [
          CardInstance(instanceId: 'd_fleet1', cardId: 'C-VAN3'),
          CardInstance(instanceId: 'd_crew', cardId: 'C-VAN1'),
          CardInstance(instanceId: 'd_fleet2', cardId: 'C-BIG5'),
          CardInstance(instanceId: 'd_rest', cardId: 'C-VAN2'),
        ],
      );

      final prompted = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_search'),
        ),
      );
      expect(prompted.pendingPrompt, isA<SelectFromRevealedPrompt>());
      final prompt = prompted.pendingPrompt! as SelectFromRevealedPrompt;
      expect(
        prompt.revealedCards.map((c) => c.instanceId),
        equals(['d_fleet1', 'd_crew', 'd_fleet2']),
      );
      expect(prompt.eligibleInstanceIds, equals(['d_crew']));

      // Picking an ineligible card fails.
      final badPick = _err(
        engine.applyAction(
          prompted,
          .p1,
          const SelectRevealedCardAction(chosenInstanceId: 'd_fleet1'),
        ),
      );
      expect(badPick.code, equals(RuleErrorCode.invalidPromptResponse));

      // Picking the eligible card adds it to hand and bottoms the rest.
      final picked = _ok(
        engine.applyAction(
          prompted,
          .p1,
          const SelectRevealedCardAction(chosenInstanceId: 'd_crew'),
        ),
      );
      expect(picked.pendingPrompt, isNull);
      expect(picked.p1.hand.map((c) => c.instanceId), equals(['d_crew']));
      expect(
        picked.p1.deck.map((c) => c.instanceId),
        equals(['d_rest', 'd_fleet1', 'd_fleet2']),
      );

      // Picking null returns all 3 revealed cards to bottom of deck.
      final declined = _ok(
        engine.applyAction(prompted, .p1, const SelectRevealedCardAction()),
      );
      expect(declined.p1.hand, isEmpty);
      expect(
        declined.p1.deck.map((c) => c.instanceId),
        equals(['d_rest', 'd_fleet1', 'd_crew', 'd_fleet2']),
      );
    });

    test('KoTargetEffect opens SelectTargetsPrompt when 2+ targets match', () {
      var state = _buildScenarioState(
        p1Hand: [CardInstance(instanceId: 'h_ko', cardId: 'C-KO')],
        p2Chars: [
          CardInstance(
            instanceId: 'p2_t1',
            cardId: 'C-ONKO',
            attachedEnergy: 1,
            turnPlayed: 2,
          ),
          CardInstance(instanceId: 'p2_t2', cardId: 'C-VAN2', turnPlayed: 2),
          CardInstance(instanceId: 'p2_big', cardId: 'C-BIG5', turnPlayed: 2),
        ],
        p2ActiveEnergy: 5,
      );

      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_ko'),
        ),
      );
      expect(state.pendingPrompt, isA<SelectTargetsPrompt>());
      final prompt = state.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.candidateInstanceIds, equals(['p2_t1', 'p2_t2']));

      // Selecting cost-5 Character (not in candidates) is rejected.
      final invalidErr = _err(
        engine.applyAction(
          state,
          .p1,
          SelectTargetsAction(targetInstanceIds: const ['p2_big']),
        ),
      );
      expect(invalidErr.code, equals(RuleErrorCode.invalidTarget));

      // Selecting p2_t1 K.O.s it, returns its attached Energy rested, triggers [On K.O.].
      final p2HandBefore = state.p2.hand.length;
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          SelectTargetsAction(targetInstanceIds: const ['p2_t1']),
        ),
      );
      expect(state.pendingPrompt, isNull);
      expect(
        state.p2.characters.map((c) => c.instanceId),
        equals(['p2_t2', 'p2_big']),
      );
      expect(state.p2.trash.map((c) => c.instanceId), equals(['p2_t1']));
      expect(state.p2.restedEnergy, equals(1));
      expect(state.p2.hand.length, equals(p2HandBefore + 1));
    });

    test('ModifyCostEffect reduces effective cost so KoTargetEffect can K.O. '
        'a higher-cost Character, and expires at end of turn', () {
      var state = _buildScenarioState(
        p1Hand: [
          CardInstance(instanceId: 'h_mod', cardId: 'C-MODCOST'),
          CardInstance(instanceId: 'h_ko', cardId: 'C-KO'),
        ],
        p2Chars: [
          CardInstance(instanceId: 'p2_big', cardId: 'C-BIG5', turnPlayed: 2),
        ],
      );

      // Before cost reduction: effectiveCost is 5.
      expect(
        state.effectiveCost(state.p2.characters.first, catalog),
        equals(5),
      );

      // Play C-MODCOST (-2 cost thisTurn) -> auto-targets sole opponent char.
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_mod'),
        ),
      );
      expect(
        state.effectiveCost(state.p2.characters.first, catalog),
        equals(3),
      );

      // Check cost modifier expires at end of turn (on a separate branch).
      final afterEnd = _ok(
        engine.applyAction(state, .p1, const EndMainPhaseAction()),
      );
      expect(afterEnd.costModifiers, isEmpty);
      expect(
        afterEnd.effectiveCost(afterEnd.p2.characters.first, catalog),
        equals(5),
      );

      // Now C-KO (maxCost: 3) can K.O. p2_big!
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_ko'),
        ),
      );
      expect(state.p2.characters, isEmpty);
      expect(state.p2.trash.map((c) => c.instanceId), equals(['p2_big']));
    });

    test('ReturnEnergyCost returns Energy to Energy Deck (rested first) and rejects '
        'when Cost Area has insufficient Energy', () {
      // Insufficient Energy in Cost Area (only 1 total in Cost Area).
      final lowEnergyState = _buildScenarioState(
        p1Chars: [
          CardInstance(
            instanceId: 'p1_dm',
            cardId: 'C-RETENERGY',
            turnPlayed: 1,
          ),
        ],
        p1ActiveEnergy: 1,
      );
      final err = _err(
        engine.applyAction(
          lowEnergyState,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_dm',
            abilityId: 'return_energy_draw',
          ),
        ),
      );
      expect(err.code, equals(RuleErrorCode.insufficientEnergy));

      // 1 rested + 2 active in Cost Area -> ReturnEnergyCost(2) takes 1 rested + 1 active.
      var state = _buildScenarioState(
        p1Chars: [
          CardInstance(
            instanceId: 'p1_dm',
            cardId: 'C-RETENERGY',
            turnPlayed: 1,
          ),
        ],
        p1ActiveEnergy: 2,
        p1RestedEnergy: 1,
      );
      final energyDeckBefore = state.p1.energyDeck;
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_dm',
            abilityId: 'return_energy_draw',
          ),
        ),
      );
      expect(state.p1.restedEnergy, equals(0));
      expect(state.p1.activeEnergy, equals(1));
      expect(state.p1.energyDeck, equals(energyDeckBefore + 2));
      expect(state.p1.totalEnergy, equals(10));
      expect(state.p1.hand.length, equals(1));
    });

    test('AddEnergyEffect adds active or rested Energy from Energy Deck', () {
      var state = _buildScenarioState(
        p1ActiveEnergy: 5,
        p1Hand: [
          CardInstance(instanceId: 'h_add_a', cardId: 'C-ADDENERGY-A'),
          CardInstance(instanceId: 'h_add_r', cardId: 'C-ADDENERGY-R'),
        ],
      );
      // Initial: activeEnergy=5, restedEnergy=0, energyDeck=5.

      // Play C-ADDENERGY-A (cost 2, adds 1 active Energy).
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_add_a'),
        ),
      );
      expect(state.p1.activeEnergy, equals(4)); // 5 - 2 + 1
      expect(state.p1.restedEnergy, equals(2));
      expect(state.p1.energyDeck, equals(4));
      expect(state.p1.totalEnergy, equals(10));

      // Play C-ADDENERGY-R (cost 2, adds 1 rested Energy).
      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_add_r'),
        ),
      );
      expect(state.p1.activeEnergy, equals(2)); // 4 - 2
      expect(state.p1.restedEnergy, equals(5)); // 2 + 2 + 1
      expect(state.p1.energyDeck, equals(3));
      expect(state.p1.totalEnergy, equals(10));
    });

    test('BounceToHandEffect returns Character to hand, resets state, returns '
        'attached Energy rested, and does not trigger [On K.O.]', () {
      var state = _buildScenarioState(
        p1Hand: [CardInstance(instanceId: 'h_bounce', cardId: 'C-BOUNCE')],
        p2Chars: [
          CardInstance(
            instanceId: 'p2_onko',
            cardId: 'C-ONKO',
            rested: true,
            attachedEnergy: 2,
            turnPlayed: 2,
          ),
        ],
        p2ActiveEnergy: 4,
      );
      final p2DeckBefore = state.p2.deck.length;

      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_bounce'),
        ),
      );
      expect(state.p2.characters, isEmpty);
      expect(state.p2.hand.map((c) => c.instanceId), equals(['p2_onko']));
      expect(state.p2.hand.first.attachedEnergy, equals(0));
      expect(state.p2.hand.first.rested, isFalse);
      expect(state.p2.hand.first.turnPlayed, equals(0));
      expect(state.p2.restedEnergy, equals(2));
      expect(state.p2.totalEnergy, equals(10));
      // Bounce is not a K.O., so [On K.O.] did NOT draw from deck.
      expect(state.p2.deck.length, equals(p2DeckBefore));
    });

    test('BottomDeckEffect places Character on bottom of deck, returns '
        'attached Energy rested, and does not trigger [On K.O.]', () {
      var state = _buildScenarioState(
        p1Hand: [CardInstance(instanceId: 'h_bot', cardId: 'C-BOTTOM')],
        p2Chars: [
          CardInstance(
            instanceId: 'p2_onko',
            cardId: 'C-ONKO',
            rested: true,
            attachedEnergy: 2,
            turnPlayed: 2,
          ),
        ],
        p2ActiveEnergy: 4,
        p2Deck: [
          CardInstance(instanceId: 'd0', cardId: 'C-VAN1'),
          CardInstance(instanceId: 'd1', cardId: 'C-VAN1'),
        ],
      );

      state = _ok(
        engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'h_bot'),
        ),
      );
      expect(state.p2.characters, isEmpty);
      expect(
        state.p2.deck.map((c) => c.instanceId),
        equals(['d0', 'd1', 'p2_onko']),
      );
      expect(state.p2.deck.last.attachedEnergy, equals(0));
      expect(state.p2.deck.last.rested, isFalse);
      expect(state.p2.deck.last.turnPlayed, equals(0));
      expect(state.p2.restedEnergy, equals(2));
      expect(state.p2.totalEnergy, equals(10));
      expect(state.p2.hand, isEmpty);
    });
  });

  test('states share lists that did not change, and nobody can edit them', () {
    final hand = [CardInstance(instanceId: 'p1_0', cardId: 'EX01-002')];
    final board = PlayerBoardState(
      seat: .p1,
      leader: CardInstance(instanceId: 'l', cardId: 'EX01-001'),
      characters: const [],
      activeEnergy: 0,
      restedEnergy: 0,
      energyDeck: GameRules.builtIn.maxEnergy,
      deck: const [],
      hand: hand,
      life: const [],
      trash: const [],
    );
    final next = board.copyWith(activeEnergy: 1);
    expect(next.hand, same(board.hand));
    hand.clear();
    expect(board.hand, hasLength(1));
    expect(next.hand.clear, throwsUnsupportedError);
  });
}

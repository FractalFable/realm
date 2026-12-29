import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

CardCatalog _buildCatalog() {
  final cards = <CardDefinition>[
    CardDefinition(
      id: 'T-L1',
      name: 'Test Captain',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 4,
      traits: const ['Voyager'],
      abilities: const [
        CardAbility(
          id: 'aura_boost',
          trigger: .yourTurnAura,
          effects: [
            ModifyPowerEffect(
              target: TargetFilter(owner: .self, zone: .leader),
              delta: 1000,
              duration: .thisTurn,
            ),
          ],
        ),
        CardAbility(
          id: 'low_life_draw',
          trigger: .activateMain,
          oncePerTurn: true,
          conditions: [LifeAtMostCondition(2)],
          effects: [DrawCardsEffect(1)],
        ),
        CardAbility(
          id: 'small_hand_draw',
          trigger: .activateMain,
          oncePerTurn: true,
          conditions: [HandAtMostCondition(1)],
          effects: [DrawCardsEffect(1)],
        ),
        CardAbility(
          id: 'trait_boost',
          trigger: .activateMain,
          oncePerTurn: true,
          conditions: [ControlsTraitCondition(trait: 'Voyager', minCount: 2)],
          effects: [
            ModifyPowerEffect(
              target: TargetFilter(owner: .self, zone: .leader),
              delta: 2000,
              duration: .thisTurn,
            ),
          ],
        ),
        CardAbility(
          id: 'swarm_check',
          trigger: .activateMain,
          oncePerTurn: true,
          conditions: [OpponentCharactersAtLeastCondition(2)],
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'T-L2',
      name: 'Rival Captain',
      type: .leader,
      colors: const {.blue},
      power: 5000,
      life: 4,
    ),
    CardDefinition(
      id: 'T-KO-DRAW',
      name: 'Martyr Scout',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      traits: const ['Voyager'],
      abilities: const [
        CardAbility(
          id: 'ko_draw',
          trigger: .onKO,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'T-KO-PROMPT',
      name: 'Martyr Tactician',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      traits: const ['Crew'],
      abilities: const [
        CardAbility(
          id: 'ko_buff',
          trigger: .onKO,
          effects: [
            ModifyPowerEffect(
              target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
              delta: 1000,
              duration: .thisTurn,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'T-KO-COND',
      name: 'Desperate Sentry',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 1000,
      abilities: const [
        CardAbility(
          id: 'ko_if_small_hand',
          trigger: .onKO,
          conditions: [HandAtMostCondition(1)],
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'T-EOT-BUFF',
      name: 'Night Watch',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      abilities: const [
        CardAbility(
          id: 'eot_pick',
          trigger: .endOfTurn,
          effects: [
            ModifyPowerEffect(
              target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
              delta: 1000,
              duration: .untilStartOfNextTurn,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'T-SWEEP',
      name: 'Twin Strike',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'sweep_two',
          trigger: .onPlay,
          effects: [
            KoTargetEffect(
              target: TargetFilter(owner: .any, zone: .character),
              maxTargets: 4,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'T-VAN',
      name: 'Deckhand',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      counter: 1000,
    ),
    CardDefinition(
      id: 'T-BLUE-VAN',
      name: 'Sailor',
      type: .character,
      colors: const {.blue},
      cost: 1,
      power: 2000,
      counter: 1000,
    ),
  ];
  final pack = CardPackManifest(
    packId: 'TEST',
    name: 'Test Pack',
    version: '1.0.0',
    cards: cards,
  );
  return CardCatalog.fromManifest(pack);
}

GameState _makeMainState({
  required PlayerSeat activePlayer,
  List<CardInstance> p1Chars = const [],
  List<CardInstance> p2Chars = const [],
  List<CardInstance> p1Hand = const [],
  List<CardInstance> p2Hand = const [],
  List<CardInstance> p1Life = const [],
  List<CardInstance> p2Life = const [],
  int p1ActiveEnergy = 5,
}) => GameState(
  matchId: 'test-tq',
  turnNumber: 3,
  firstPlayer: .p1,
  activePlayer: activePlayer,
  phase: .main,
  rngState: 99,
  sequence: 10,
  p1: PlayerBoardState(
    seat: .p1,
    leader: CardInstance(instanceId: 'p1_leader', cardId: 'T-L1'),
    characters: p1Chars,
    activeEnergy: p1ActiveEnergy,
    restedEnergy: 0,
    energyDeck: 10 - p1ActiveEnergy,
    deck: [
      for (var i = 0; i < 10; i++)
        CardInstance(instanceId: 'p1_d$i', cardId: 'T-VAN'),
    ],
    hand: p1Hand,
    life: p1Life,
    trash: const [],
  ),
  p2: PlayerBoardState(
    seat: .p2,
    leader: CardInstance(instanceId: 'p2_leader', cardId: 'T-L2'),
    characters: p2Chars,
    activeEnergy: 5,
    restedEnergy: 0,
    energyDeck: 5,
    deck: [
      for (var i = 0; i < 10; i++)
        CardInstance(instanceId: 'p2_d$i', cardId: 'T-BLUE-VAN'),
    ],
    hand: p2Hand,
    life: p2Life,
    trash: const [],
  ),
);

void main() {
  group('AbilityCondition JSON & enforcement', () {
    test('round-trips all 4 AbilityCondition kinds and rejects unknown', () {
      const conditions = <AbilityCondition>[
        LifeAtMostCondition(2),
        HandAtMostCondition(3),
        ControlsTraitCondition(trait: 'Voyager'),
        ControlsTraitCondition(trait: 'Crew', minCount: 2),
        OpponentCharactersAtLeastCondition(3),
      ];
      const ability = CardAbility(
        id: 'cond_test',
        trigger: .activateMain,
        conditions: conditions,
        effects: [DrawCardsEffect(1)],
      );
      final encoded = ability.toJson();
      final decoded = CardAbility.fromJson(encoded);
      expect(decoded.conditions.length, 5);
      expect(
        decoded.conditions.map((c) => c.toJson()).toList(),
        conditions.map((c) => c.toJson()).toList(),
      );
      expect(
        () => AbilityCondition.fromJson({'kind': 'bogus'}),
        throwsArgumentError,
      );
      expect(jsonEncode(encoded).contains('don'), isFalse);
    });

    test('enforces all 4 conditions on activateMain and legalActions', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      final lifeCards = [
        CardInstance(instanceId: 'l1', cardId: 'T-VAN'),
        CardInstance(instanceId: 'l2', cardId: 'T-VAN'),
        CardInstance(instanceId: 'l3', cardId: 'T-VAN'),
      ];
      final blocked = _makeMainState(
        activePlayer: .p1,
        p1Life: lifeCards,
        p1Hand: [
          CardInstance(instanceId: 'h1', cardId: 'T-VAN'),
          CardInstance(instanceId: 'h2', cardId: 'T-VAN'),
        ],
      );
      for (final id in [
        'low_life_draw',
        'small_hand_draw',
        'trait_boost',
        'swarm_check',
      ]) {
        final res = engine.applyAction(
          blocked,
          .p1,
          ActivateAbilityAction(sourceInstanceId: 'p1_leader', abilityId: id),
        );
        expect(res.isOk, isFalse, reason: '$id should be blocked');
        expect(res.errorOrNull?.code, RuleErrorCode.abilityUnavailable);
      }
      expect(
        engine
            .legalActions(blocked, .p1)
            .whereType<ActivateAbilityAction>()
            .map((a) => a.abilityId),
        isEmpty,
      );

      final allowed = _makeMainState(
        activePlayer: .p1,
        p1Life: lifeCards.sublist(0, 2),
        p1Hand: [CardInstance(instanceId: 'h1', cardId: 'T-VAN')],
        p1Chars: [CardInstance(instanceId: 'p1_c1', cardId: 'T-KO-DRAW')],
        p2Chars: [
          CardInstance(instanceId: 'p2_c1', cardId: 'T-BLUE-VAN'),
          CardInstance(instanceId: 'p2_c2', cardId: 'T-BLUE-VAN'),
        ],
      );
      for (final id in [
        'low_life_draw',
        'small_hand_draw',
        'trait_boost',
        'swarm_check',
      ]) {
        final res = engine.applyAction(
          allowed,
          .p1,
          ActivateAbilityAction(sourceInstanceId: 'p1_leader', abilityId: id),
        );
        expect(res.isOk, isTrue, reason: '$id should succeed');
      }
    });
  });

  group('pendingTriggers queue', () {
    test(
      'orders simultaneous onKO triggers turn-player first then board position',
      () {
        final catalog = _buildCatalog();
        final engine = GameEngine(catalog);
        final state = _makeMainState(
          activePlayer: .p1,
          p1Hand: [CardInstance(instanceId: 'ev1', cardId: 'T-SWEEP')],
          p1Chars: [
            CardInstance(instanceId: 'p1_c0', cardId: 'T-KO-DRAW'),
            CardInstance(instanceId: 'p1_c1', cardId: 'T-KO-DRAW'),
          ],
          p2Chars: [
            CardInstance(instanceId: 'p2_c0', cardId: 'T-KO-DRAW'),
            CardInstance(instanceId: 'p2_c1', cardId: 'T-KO-DRAW'),
          ],
        );

        final played = engine.applyAction(
          state,
          .p1,
          const PlayCardAction(handInstanceId: 'ev1'),
        );
        expect(played.isOk, isTrue);
        final prompt =
            played.valueOrNull!.pendingPrompt! as SelectTargetsPrompt;
        expect(
          prompt.candidateInstanceIds,
          unorderedEquals(['p1_c0', 'p1_c1', 'p2_c0', 'p2_c1']),
        );
        // Intentionally pick targets in scrambled order: p2_c1, p1_c1, p2_c0, p1_c0.
        final resolved = engine.applyAction(
          played.valueOrNull!,
          .p1,
          SelectTargetsAction(
            targetInstanceIds: const ['p2_c1', 'p1_c1', 'p2_c0', 'p1_c0'],
          ),
        );
        expect(resolved.isOk, isTrue);
        final triggerSources = [
          for (final entry in resolved.valueOrNull!.log)
            if (entry.type == 'abilityTriggered') entry.sourceInstanceId,
        ];
        expect(triggerSources, ['ev1', 'p1_c0', 'p1_c1', 'p2_c0', 'p2_c1']);
      },
    );

    test('pauses on prompt mid-queue and resolves next trigger afterwards', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      // p1_c0 has onKO -> SelectTargetsPrompt (since leader + p1_c1 are valid targets).
      // p1_c1 is ALSO KO'd simultaneously and has onKO -> draw(1).
      final state = _makeMainState(
        activePlayer: .p1,
        p1Hand: [CardInstance(instanceId: 'ev1', cardId: 'T-SWEEP')],
        p1Chars: [
          CardInstance(instanceId: 'p1_c0', cardId: 'T-KO-PROMPT'),
          CardInstance(instanceId: 'p1_c1', cardId: 'T-KO-DRAW'),
          CardInstance(instanceId: 'p1_keep', cardId: 'T-VAN'),
        ],
      );

      final played = engine
          .applyAction(state, .p1, const PlayCardAction(handInstanceId: 'ev1'))
          .valueOrNull!;
      final asked = engine
          .applyAction(
            played,
            .p1,
            SelectTargetsAction(targetInstanceIds: const ['p1_c0', 'p1_c1']),
          )
          .valueOrNull!;
      final paused = engine
          .applyAction(
            asked,
            .p1,
            const ConfirmAbilityAction(use: true, index: 0),
          )
          .valueOrNull!;

      expect(paused.pendingPrompt, isA<SelectTargetsPrompt>());
      expect(paused.pendingTriggers.length, 1);
      expect(paused.pendingTriggers.single.sourceInstanceId, 'p1_c1');
      // Second trigger has NOT drawn yet!
      expect(paused.p1.hand.length, 0);

      final finished = engine
          .applyAction(
            paused,
            .p1,
            SelectTargetsAction(targetInstanceIds: const ['p1_leader']),
          )
          .valueOrNull!;
      expect(finished.pendingPrompt, isNull);
      expect(finished.pendingTriggers, isEmpty);
      expect(finished.p1.hand.length, 1);
      expect(finished.effectivePower(.p1, finished.p1.leader, catalog), 6000);
    });

    test('re-checks conditions at resolution time when earlier trigger changes state', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      // p1 plays T-SWEEP (hand 1 -> 0). p1_c0 draws 1 (hand 0 -> 1 -> wait, add 1 card so 1 -> 2).
      final state = _makeMainState(
        activePlayer: .p1,
        p1Hand: [
          CardInstance(instanceId: 'ev1', cardId: 'T-SWEEP'),
          CardInstance(instanceId: 'keep1', cardId: 'T-VAN'),
        ],
        p1Chars: [
          CardInstance(instanceId: 'p1_c0', cardId: 'T-KO-DRAW'),
          CardInstance(instanceId: 'p1_c1', cardId: 'T-KO-COND'),
        ],
      );
      final played = engine
          .applyAction(state, .p1, const PlayCardAction(handInstanceId: 'ev1'))
          .valueOrNull!;
      final asked = engine
          .applyAction(
            played,
            .p1,
            SelectTargetsAction(targetInstanceIds: const ['p1_c0', 'p1_c1']),
          )
          .valueOrNull!;
      GameState first(int index) => engine
          .applyAction(
            asked,
            .p1,
            ConfirmAbilityAction(use: true, index: index),
          )
          .valueOrNull!;
      // The other way around, both happen.
      expect(first(1).p1.hand.length, 3);
      final done = first(0);
      // After T-KO-DRAW drew 1 card, hand became 2, so T-KO-COND (handAtMost 1) skipped!
      expect(done.p1.hand.length, 2);
      expect(done.pendingTriggers, isEmpty);
    });

    test(
      'yourTurnAura triggers at start of turn and endOfTurn pauses before pass',
      () {
        final catalog = _buildCatalog();
        final engine = GameEngine(catalog);
        final state = _makeMainState(
          activePlayer: .p1,
          p1Chars: [
            CardInstance(instanceId: 'p1_eot', cardId: 'T-EOT-BUFF'),
            CardInstance(instanceId: 'p1_keep', cardId: 'T-VAN'),
          ],
        );
        final ended = engine
            .applyAction(state, .p1, const EndMainPhaseAction())
            .valueOrNull!;
        // Pauses on p1's endOfTurn prompt before passing to p2.
        expect(ended.activePlayer, PlayerSeat.p1);
        expect(ended.pendingPrompt, isA<SelectTargetsPrompt>());
        final afterP1Eot = engine
            .applyAction(
              ended,
              .p1,
              SelectTargetsAction(targetInstanceIds: const ['p1_leader']),
            )
            .valueOrNull!;
        expect(afterP1Eot.activePlayer, PlayerSeat.p2);
        expect(afterP1Eot.turnNumber, 4);

        // End p2 turn -> starts p1 turn 5 -> p1's leader yourTurnAura fires automatically!
        final backToP1 = engine
            .applyAction(afterP1Eot, .p2, const EndMainPhaseAction())
            .valueOrNull!;
        expect(backToP1.activePlayer, PlayerSeat.p1);
        expect(backToP1.turnNumber, 5);
        expect(backToP1.effectivePower(.p1, backToP1.p1.leader, catalog), 6000);
      },
    );

    test(
      'skips queued non-onKO triggers when source left play or lost Energy',
      () {
        final catalog = _buildCatalog();
        final engine = GameEngine(catalog);
        // p1_eot_missing is not on the board; p1_leader has attachedEnergy: 0 (< 1).
        final state = _makeMainState(activePlayer: .p1).copyWith(
          pendingTriggers: [
            PendingTrigger(
              controller: .p1,
              sourceInstanceId: 'p1_eot_missing',
              sourceCardId: 'T-EOT-BUFF',
              abilityId: 'eot_pick',
              trigger: .endOfTurn,
              effects: const [DrawCardsEffect(1)],
            ),
            PendingTrigger(
              controller: .p1,
              sourceInstanceId: 'p1_leader',
              sourceCardId: 'T-L1',
              abilityId: 'needs_energy',
              trigger: .whenAttacking,
              energyRequired: 1,
              effects: const [DrawCardsEffect(1)],
            ),
          ],
        );
        // End turn drains pendingTriggers before finishing end phase.
        final res = engine.applyAction(state, .p1, const EndMainPhaseAction());
        expect(res.isOk, isTrue);
        final next = res.valueOrNull!;
        expect(next.pendingTriggers, isEmpty);
        // p1 did not draw from either skipped trigger.
        expect(next.p1.hand, isEmpty);
      },
    );
  });

  group('Projector & GameLogEntry safety', () {
    test('projectGameState redacts hidden-zone pendingTrigger fields', () {
      final state =
          _makeMainState(
            activePlayer: .p1,
            p1Hand: [
              CardInstance(instanceId: 'secret_hand', cardId: 'T-KO-DRAW'),
            ],
            p1Life: [
              CardInstance(instanceId: 'secret_life', cardId: 'T-KO-DRAW'),
            ],
            p1Chars: [
              CardInstance(instanceId: 'pub_char', cardId: 'T-KO-DRAW'),
            ],
          ).copyWith(
            pendingTriggers: [
              PendingTrigger(
                controller: .p1,
                sourceInstanceId: 'pub_char',
                sourceCardId: 'T-KO-DRAW',
                abilityId: 'ko_draw',
                trigger: .onKO,
                effects: const [DrawCardsEffect(1)],
              ),
              PendingTrigger(
                controller: .p1,
                sourceInstanceId: 'secret_hand',
                sourceCardId: 'T-KO-DRAW',
                abilityId: 'secret_ability',
                trigger: .onPlay,
                effects: const [DrawCardsEffect(1)],
              ),
              PendingTrigger(
                controller: .p1,
                sourceInstanceId: 'secret_life',
                sourceCardId: 'T-KO-DRAW',
                abilityId: 'life_secret',
                trigger: .lifeTrigger,
                effects: const [DrawCardsEffect(1)],
              ),
            ],
          );

      for (final viewer in ViewerRole.values) {
        final projected = projectGameState(state, viewer);
        final roundTripped = ProjectedGameState.fromJson(projected.toJson());
        expect(roundTripped.pendingTriggers.length, 3);
        expect(roundTripped.pendingTriggers[0].sourceInstanceId, 'pub_char');
        expect(roundTripped.pendingTriggers[0].sourceCardId, 'T-KO-DRAW');
        expect(roundTripped.pendingTriggers[1].sourceInstanceId, isNull);
        expect(roundTripped.pendingTriggers[1].sourceCardId, isNull);
        expect(roundTripped.pendingTriggers[1].abilityId, 'hidden');
        expect(roundTripped.pendingTriggers[2].sourceInstanceId, isNull);
        expect(roundTripped.pendingTriggers[2].sourceCardId, isNull);
        expect(roundTripped.pendingTriggers[2].abilityId, 'hidden');
        if (viewer != .p1) {
          expect(
            jsonEncode(projected.toJson()),
            isNot(contains('secret_hand')),
          );
        }
        expect(jsonEncode(projected.toJson()), isNot(contains('secret_life')));
      }
    });

    test('GameLogEntry supports structured fields and lenient decode', () {
      const entry = GameLogEntry(
        sequence: 7,
        turnNumber: 3,
        actor: .p1,
        type: 'attackDeclared',
        kind: 'attack',
        sourceInstanceId: 'p1_leader',
        targetInstanceIds: ['p2_leader'],
        message: 'P1 attacked.',
      );
      final decoded = GameLogEntry.fromJson(entry.toJson());
      expect(decoded.kind, 'attack');
      expect(decoded.sourceInstanceId, 'p1_leader');
      expect(decoded.targetInstanceIds, ['p2_leader']);

      // Legacy entry without new fields + unexpected types.
      final lenient = GameLogEntry.fromJson({
        'sequence': 1,
        'turnNumber': 1,
        'type': 'turnStarted',
        'message': 'Turn 1',
        'kind': 42,
        'sourceInstanceId': '',
        'targetInstanceIds': ['p1_leader', 99, ''],
      });
      expect(lenient.kind, isNull);
      expect(lenient.sourceInstanceId, isNull);
      expect(lenient.targetInstanceIds, ['p1_leader']);
    });
  });
}

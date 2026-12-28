import 'dart:convert';

import 'package:corsair_core/src/ability.dart';
import 'package:corsair_core/src/card_catalog.dart';
import 'package:corsair_core/src/deck.dart';
import 'package:corsair_core/src/game_engine.dart';
import 'package:corsair_core/src/game_state.dart';
import 'package:corsair_core/src/projector.dart';
import 'package:test/test.dart';

CardCatalog _buildTestCatalog() {
  final cards = <CardDefinition>[
    // Player 1 (Red) — distinct IDs so leak checks are unambiguous.
    CardDefinition(
      id: 'R-L01',
      name: 'Red Captain',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 5,
    ),
    CardDefinition(
      id: 'R-SEARCH',
      name: 'Red Lookout',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      counter: 1000,
      traits: const ['Vanguard'],
      abilities: const [
        CardAbility(
          id: 'r_search_on_play',
          trigger: .onPlay,
          effects: [
            SearchTopDeckEffect(
              lookCount: 3,
              filter: TargetFilter(
                owner: .self,
                zone: .deckTop,
                requiredTrait: 'Vanguard',
              ),
            ),
          ],
        ),
      ],
    ),
    for (var i = 1; i <= 12; i++)
      CardDefinition(
        id: 'R-C${i.toString().padLeft(2, '0')}',
        name: 'Red Crew $i',
        type: .character,
        colors: const {.red},
        cost: (i % 3) + 1,
        power: 3000 + (i % 3) * 1000,
        counter: 1000,
        traits: const ['Vanguard'],
      ),
    CardDefinition(
      id: 'R-STG',
      name: 'Red Ship',
      type: .stage,
      colors: const {.red},
      cost: 1,
    ),

    // Player 2 (Blue) — completely disjoint IDs.
    CardDefinition(
      id: 'B-L01',
      name: 'Blue Admiral',
      type: .leader,
      colors: const {.blue},
      power: 5000,
      life: 5,
    ),
    CardDefinition(
      id: 'B-TRIG',
      name: 'Blue Ambush',
      type: .character,
      colors: const {.blue},
      cost: 2,
      power: 3000,
      counter: 1000,
      traits: const ['Fleet'],
      triggerText: '[Trigger] Draw 1 card.',
      abilities: const [
        CardAbility(
          id: 'b_trig_life',
          trigger: .lifeTrigger,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    for (var i = 1; i <= 12; i++)
      CardDefinition(
        id: 'B-C${i.toString().padLeft(2, '0')}',
        name: 'Blue Sailor $i',
        type: .character,
        colors: const {.blue},
        cost: (i % 3) + 1,
        power: 3000 + (i % 3) * 1000,
        counter: 1000,
        traits: const ['Fleet'],
      ),
  ];

  return CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'test-projector',
      name: 'Projector Test Pack',
      version: '1.0.0',
      cards: cards,
    ),
  );
}

DeckList _buildRedDeck() => DeckList(
  name: 'Red Test Deck',
  leaderId: 'R-L01',
  mainDeck: [
    const DeckEntry(cardId: 'R-SEARCH', count: 4),
    const DeckEntry(cardId: 'R-STG', count: 2),
    for (var i = 1; i <= 11; i++)
      DeckEntry(cardId: 'R-C${i.toString().padLeft(2, '0')}', count: 4),
  ],
);

DeckList _buildBlueDeck() => DeckList(
  name: 'Blue Test Deck',
  leaderId: 'B-L01',
  mainDeck: [
    const DeckEntry(cardId: 'B-TRIG', count: 4),
    const DeckEntry(cardId: 'B-C12', count: 2),
    for (var i = 1; i <= 11; i++)
      DeckEntry(cardId: 'B-C${i.toString().padLeft(2, '0')}', count: 4),
  ],
);

GameState _buildSyntheticState({
  PendingPrompt? pendingPrompt,
  List<CardInstance>? p1Life,
  List<CardInstance>? p2Life,
}) => GameState(
  matchId: 'match-proj-1',
  turnNumber: 3,
  firstPlayer: .p1,
  activePlayer: .p1,
  phase: .main,
  p1: PlayerBoardState(
    seat: .p1,
    leader: CardInstance(instanceId: 'p1_leader', cardId: 'R-L01'),
    characters: [
      CardInstance(
        instanceId: 'p1_char_1',
        cardId: 'R-C01',
        attachedEnergy: 1,
        turnPlayed: 1,
      ),
    ],
    stage: CardInstance(instanceId: 'p1_stage_1', cardId: 'R-STG'),
    activeEnergy: 2,
    restedEnergy: 1,
    energyDeck: 6,
    deck: [
      CardInstance(instanceId: 'p1_deck_0', cardId: 'SECRET-P1-DECK-0'),
      CardInstance(instanceId: 'p1_deck_1', cardId: 'SECRET-P1-DECK-1'),
    ],
    hand: [
      CardInstance(instanceId: 'p1_hand_0', cardId: 'SECRET-P1-HAND-0'),
      CardInstance(instanceId: 'p1_hand_1', cardId: 'SECRET-P1-HAND-1'),
    ],
    life:
        p1Life ??
        [
          CardInstance(instanceId: 'p1_life_0', cardId: 'SECRET-P1-LIFE-DOWN'),
          CardInstance(
            instanceId: 'p1_life_1',
            cardId: 'PUBLIC-P1-LIFE-UP',
            faceUp: true,
          ),
        ],
    trash: [CardInstance(instanceId: 'p1_trash_0', cardId: 'R-C02')],
  ),
  p2: PlayerBoardState(
    seat: .p2,
    leader: CardInstance(instanceId: 'p2_leader', cardId: 'B-L01'),
    characters: [
      CardInstance(
        instanceId: 'p2_char_1',
        cardId: 'B-C01',
        rested: true,
        turnPlayed: 2,
      ),
    ],
    activeEnergy: 2,
    restedEnergy: 0,
    energyDeck: 8,
    deck: [CardInstance(instanceId: 'p2_deck_0', cardId: 'SECRET-P2-DECK-0')],
    hand: [
      CardInstance(instanceId: 'p2_hand_0', cardId: 'SECRET-P2-HAND-0'),
      CardInstance(instanceId: 'p2_hand_1', cardId: 'SECRET-P2-HAND-1'),
      CardInstance(instanceId: 'p2_hand_2', cardId: 'SECRET-P2-HAND-2'),
    ],
    life:
        p2Life ??
        [
          CardInstance(instanceId: 'p2_life_0', cardId: 'SECRET-P2-LIFE-DOWN'),
          CardInstance(
            instanceId: 'p2_life_1',
            cardId: 'PUBLIC-P2-LIFE-UP',
            faceUp: true,
          ),
        ],
    trash: [CardInstance(instanceId: 'p2_trash_0', cardId: 'B-C02')],
  ),
  pendingPrompt: pendingPrompt,
  rngState: 0xDEADBEEF,
  sequence: 7,
  log: const [
    GameLogEntry(
      sequence: 1,
      turnNumber: 1,
      actor: .p1,
      type: 'turnStarted',
      message: 'P1 turn 1 started.',
    ),
  ],
);

void _expectStatesEqual(GameState actual, GameState expected) {
  expect(actual.matchId, expected.matchId);
  expect(actual.turnNumber, expected.turnNumber);
  expect(actual.firstPlayer, expected.firstPlayer);
  expect(actual.activePlayer, expected.activePlayer);
  expect(actual.phase, expected.phase);
  expect(actual.rngState, expected.rngState);
  expect(actual.sequence, expected.sequence);
  expect(actual.winner, expected.winner);
  expect(actual.endReason, expected.endReason);
  expect(actual.battle?.toJson(), expected.battle?.toJson());
  expect(actual.pendingPrompt?.toJson(), expected.pendingPrompt?.toJson());
  expect(
    [for (final m in actual.powerModifiers) m.toJson()],
    [for (final m in expected.powerModifiers) m.toJson()],
  );
  expect(
    [for (final m in actual.costModifiers) m.toJson()],
    [for (final m in expected.costModifiers) m.toJson()],
  );
  expect(
    [for (final e in actual.log) e.toJson()],
    [for (final e in expected.log) e.toJson()],
  );

  for (final seat in PlayerSeat.values) {
    final a = actual.boardOf(seat);
    final e = expected.boardOf(seat);
    expect(a.seat, e.seat);
    expect(a.leader, e.leader);
    expect(a.characters, e.characters);
    expect(a.stage, e.stage);
    expect(a.activeEnergy, e.activeEnergy);
    expect(a.restedEnergy, e.restedEnergy);
    expect(a.energyDeck, e.energyDeck);
    expect(a.deck, e.deck);
    expect(a.hand, e.hand);
    expect(a.life, e.life);
    expect(a.trash, e.trash);
  }
}

void main() {
  group('ViewerRole', () {
    test('fromName parses valid roles and rejects unknown values', () {
      expect(ViewerRole.fromName('p1'), ViewerRole.p1);
      expect(ViewerRole.fromName('p2'), ViewerRole.p2);
      expect(ViewerRole.fromName('spectator'), ViewerRole.spectator);
      expect(ViewerRole.p1.seat, PlayerSeat.p1);
      expect(ViewerRole.p2.seat, PlayerSeat.p2);
      expect(ViewerRole.spectator.seat, isNull);
      expect(() => ViewerRole.fromName('judge'), throwsArgumentError);
    });
  });

  group('ProjectedLifeSlot', () {
    test('face-down omits cardId and strips cardId on fromJson', () {
      const slot = ProjectedLifeSlot(instanceId: 'p1_life_0', faceUp: false);
      expect(slot.cardId, isNull);
      final encoded = slot.toJson();
      expect(encoded.containsKey('cardId'), isFalse);
      expect(ProjectedLifeSlot.fromJson(encoded), slot);

      final sanitized = ProjectedLifeSlot.fromJson(const {
        'instanceId': 'p1_life_0',
        'faceUp': false,
        'cardId': 'LEAKED-CARD',
      });
      expect(sanitized.faceUp, isFalse);
      expect(sanitized.cardId, isNull);
    });

    test('face-up preserves cardId through JSON round-trip', () {
      const slot = ProjectedLifeSlot(
        instanceId: 'p1_life_1',
        faceUp: true,
        cardId: 'R-C01',
      );
      final encoded = slot.toJson();
      expect(encoded['cardId'], 'R-C01');
      expect(ProjectedLifeSlot.fromJson(encoded), slot);
    });

    test('asserts if constructed face-down with a non-null cardId', () {
      expect(
        () => ProjectedLifeSlot(
          instanceId: 'p1_life_0',
          faceUp: false,
          cardId: 'SHOULD-FAIL',
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('ProjectedPlayerBoard JSON round-trip', () {
    test('round-trips visible and hidden hands accurately', () {
      final state = _buildSyntheticState();
      final p1View = projectGameState(state, .p1);

      final p1Decoded = ProjectedPlayerBoard.fromJson(
        jsonDecode(jsonEncode(p1View.p1.toJson())) as Map<String, Object?>,
      );
      expect(p1Decoded.seat, PlayerSeat.p1);
      expect(p1Decoded.leader, p1View.p1.leader);
      expect(p1Decoded.characters, p1View.p1.characters);
      expect(p1Decoded.stage, p1View.p1.stage);
      expect(p1Decoded.activeEnergy, p1View.p1.activeEnergy);
      expect(p1Decoded.restedEnergy, p1View.p1.restedEnergy);
      expect(p1Decoded.energyDeck, p1View.p1.energyDeck);
      expect(p1Decoded.trash, p1View.p1.trash);
      expect(p1Decoded.deckCount, p1View.p1.deckCount);
      expect(p1Decoded.handCount, p1View.p1.handCount);
      expect(p1Decoded.life, p1View.p1.life);
      expect(p1Decoded.visibleHand, p1View.p1.visibleHand);

      final p2Json = p1View.p2.toJson();
      expect(p2Json.containsKey('visibleHand'), isFalse);
      final p2Decoded = ProjectedPlayerBoard.fromJson(
        jsonDecode(jsonEncode(p2Json)) as Map<String, Object?>,
      );
      expect(p2Decoded.visibleHand, isNull);
      expect(p2Decoded.handCount, 3);
      expect(p2Decoded.deckCount, 1);
      expect(p2Decoded.life, p1View.p2.life);

      // Empty owner hand remains non-null through JSON round-trip.
      final emptyHandState = state.copyWith(
        p1: state.p1.copyWith(hand: const []),
      );
      final emptyP1View = projectGameState(emptyHandState, .p1);
      final emptyP1Decoded = ProjectedPlayerBoard.fromJson(
        jsonDecode(jsonEncode(emptyP1View.p1.toJson())) as Map<String, Object?>,
      );
      expect(emptyP1Decoded.visibleHand, isEmpty);
      expect(emptyP1Decoded.handCount, 0);
    });
  });

  group('projectGameState visibility & redaction', () {
    test(
      'P1 sees P1 hand, NEVER P2 hand, never decks, never face-down Life',
      () {
        final state = _buildSyntheticState();
        final projected = projectGameState(state, .p1);

        expect(projected.viewer, ViewerRole.p1);
        expect(projected.p1.visibleHand, state.p1.hand);
        expect(projected.p1.handCount, 2);
        expect(projected.p2.visibleHand, isNull);
        expect(projected.p2.handCount, 3);
        expect(projected.p1.deckCount, 2);
        expect(projected.p2.deckCount, 1);

        // Face-down Life hides cardId even from owner; face-up shows cardId.
        expect(projected.p1.life[0].faceUp, isFalse);
        expect(projected.p1.life[0].cardId, isNull);
        expect(projected.p1.life[1].faceUp, isTrue);
        expect(projected.p1.life[1].cardId, 'PUBLIC-P1-LIFE-UP');

        expect(projected.p2.life[0].faceUp, isFalse);
        expect(projected.p2.life[0].cardId, isNull);
        expect(projected.p2.life[1].faceUp, isTrue);
        expect(projected.p2.life[1].cardId, 'PUBLIC-P2-LIFE-UP');

        final jsonMap = projected.toJson();
        final wire = jsonEncode(jsonMap);

        // P1 hand cards ARE present.
        expect(wire, contains('SECRET-P1-HAND-0'));
        expect(wire, contains('SECRET-P1-HAND-1'));
        expect(wire, contains('PUBLIC-P1-LIFE-UP'));
        expect(wire, contains('PUBLIC-P2-LIFE-UP'));

        // P2 hand cards, both decks, and face-down Life cards NEVER leak.
        for (final card in state.p2.hand) {
          expect(wire, isNot(contains(card.cardId)));
        }
        expect(wire, isNot(contains('SECRET-P1-DECK')));
        expect(wire, isNot(contains('SECRET-P2-DECK')));
        expect(wire, isNot(contains('SECRET-P1-LIFE-DOWN')));
        expect(wire, isNot(contains('SECRET-P2-LIFE-DOWN')));

        // rngState is NEVER in JSON.
        expect(jsonMap.containsKey('rngState'), isFalse);
        expect(wire, isNot(contains('rngState')));
        expect(wire, isNot(contains(state.rngState.toString())));
      },
    );

    test('P2 sees P2 hand and NEVER P1 hand', () {
      final state = _buildSyntheticState();
      final projected = projectGameState(state, .p2);

      expect(projected.p1.visibleHand, isNull);
      expect(projected.p2.visibleHand, state.p2.hand);

      final wire = jsonEncode(projected.toJson());
      for (final card in state.p2.hand) {
        expect(wire, contains(card.cardId));
      }
      for (final card in state.p1.hand) {
        expect(wire, isNot(contains(card.cardId)));
      }
      expect(wire, isNot(contains('SECRET-P1-LIFE-DOWN')));
      expect(wire, isNot(contains('SECRET-P2-LIFE-DOWN')));
      expect(wire, isNot(contains('rngState')));
    });

    test('spectator sees neither hand, no decks, no face-down Life', () {
      final state = _buildSyntheticState();
      final projected = projectGameState(state, .spectator);

      expect(projected.p1.visibleHand, isNull);
      expect(projected.p2.visibleHand, isNull);
      expect(projected.p1.handCount, 2);
      expect(projected.p2.handCount, 3);
      expect(projected.p1.life[0].cardId, isNull);
      expect(projected.p1.life[1].cardId, 'PUBLIC-P1-LIFE-UP');
      expect(projected.p2.life[0].cardId, isNull);
      expect(projected.p2.life[1].cardId, 'PUBLIC-P2-LIFE-UP');

      final jsonMap = projected.toJson();
      final wire = jsonEncode(jsonMap);
      for (final card in [...state.p1.hand, ...state.p2.hand]) {
        expect(wire, isNot(contains(card.cardId)));
      }
      expect(wire, isNot(contains('SECRET-P1-DECK')));
      expect(wire, isNot(contains('SECRET-P2-DECK')));
      expect(wire, isNot(contains('SECRET-P1-LIFE-DOWN')));
      expect(wire, isNot(contains('SECRET-P2-LIFE-DOWN')));
      expect(jsonMap.containsKey('rngState'), isFalse);
      expect(wire, isNot(contains('rngState')));
    });

    test('open hands show both hands and their log lines, and no more', () {
      final state = _buildSyntheticState().copyWith(
        log: const [
          GameLogEntry(
            sequence: 1,
            turnNumber: 1,
            actor: .p1,
            type: 'draw',
            message: 'P1 draws a card.',
            hidden: 'P1 draws SECRET-DRAW-1.',
            hiddenFor: .p1,
          ),
          GameLogEntry(
            sequence: 2,
            turnNumber: 1,
            actor: .p2,
            type: 'draw',
            message: 'P2 draws a card.',
            hidden: 'P2 draws SECRET-DRAW-2.',
            hiddenFor: .p2,
          ),
        ],
      );
      final open = projectGameState(state, .spectator, openHands: true);
      expect(open.viewer, ViewerRole.spectator);
      expect(open.p1.visibleHand, state.p1.hand);
      expect(open.p2.visibleHand, state.p2.hand);
      final wire = jsonEncode(open.toJson());
      expect(wire, contains('SECRET-DRAW-1'));
      expect(wire, contains('SECRET-DRAW-2'));
      expect(wire, isNot(contains('SECRET-P1-DECK')));
      expect(wire, isNot(contains('SECRET-P2-DECK')));
      expect(wire, isNot(contains('SECRET-P1-LIFE-DOWN')));
      expect(wire, isNot(contains('SECRET-P2-LIFE-DOWN')));

      final closed = jsonEncode(projectGameState(state, .spectator).toJson());
      expect(closed, isNot(contains('SECRET-DRAW')));
    });

    test('SelectFromRevealedPrompt visible to owner, redacted for opponent & spectator', () {
      final prompt = SelectFromRevealedPrompt(
        player: .p1,
        sourceInstanceId: 'p1_char_1',
        revealedCards: [
          CardInstance(instanceId: 'p1_rev_0', cardId: 'SECRET-REV-0'),
          CardInstance(instanceId: 'p1_rev_1', cardId: 'SECRET-REV-1'),
        ],
        eligibleInstanceIds: const ['p1_rev_0'],
      );
      final state = _buildSyntheticState(pendingPrompt: prompt);

      final p1View = projectGameState(state, .p1);
      expect(p1View.pendingPrompt, isA<VisiblePrompt>());
      final p1Wire = jsonEncode(p1View.toJson());
      expect(p1Wire, contains('SECRET-REV-0'));
      expect(p1Wire, contains('SECRET-REV-1'));

      for (final viewer in const [ViewerRole.p2, ViewerRole.spectator]) {
        final view = projectGameState(state, viewer);
        expect(view.pendingPrompt, const WaitingOnOpponentPrompt(player: .p1));
        final jsonMap = view.toJson();
        expect(jsonMap['pendingPrompt'], const {
          'kind': 'waitingOnOpponent',
          'player': 'p1',
        });
        final wire = jsonEncode(jsonMap);
        expect(wire, isNot(contains('SECRET-REV-0')));
        expect(wire, isNot(contains('SECRET-REV-1')));
        expect(wire, isNot(contains('revealedCards')));
      }
    });

    test('LifeTriggerPrompt visible to defender, redacted for attacker & spectator', () {
      final prompt = LifeTriggerPrompt(
        player: .p2,
        lifeCard: CardInstance(
          instanceId: 'p2_life_trig',
          cardId: 'SECRET-LIFE-TRIGGER-CARD',
        ),
      );
      final state = _buildSyntheticState(pendingPrompt: prompt);

      final p2View = projectGameState(state, .p2);
      expect(p2View.pendingPrompt, isA<VisiblePrompt>());
      expect(jsonEncode(p2View.toJson()), contains('SECRET-LIFE-TRIGGER-CARD'));

      for (final viewer in const [ViewerRole.p1, ViewerRole.spectator]) {
        final view = projectGameState(state, viewer);
        expect(view.pendingPrompt, const WaitingOnOpponentPrompt(player: .p2));
        final jsonMap = view.toJson();
        expect(jsonMap['pendingPrompt'], const {
          'kind': 'waitingOnOpponent',
          'player': 'p2',
        });
        final wire = jsonEncode(jsonMap);
        expect(wire, isNot(contains('SECRET-LIFE-TRIGGER-CARD')));
        expect(wire, isNot(contains('lifeCard')));
      }
    });

    test('public prompts remain visible to all viewers', () {
      final state = _buildSyntheticState(
        pendingPrompt: const MulliganPrompt(player: .p1),
      );
      for (final viewer in ViewerRole.values) {
        final view = projectGameState(state, viewer);
        expect(view.pendingPrompt, isA<VisiblePrompt>());
        expect(view.toJson()['pendingPrompt'], const {
          'kind': 'mulligan',
          'player': 'p1',
        });
      }
    });

    test(
      'real engine SearchTopDeckEffect and LifeTriggerPrompt redact cleanly',
      () {
        final catalog = _buildTestCatalog();
        final engine = GameEngine(catalog);

        // Construct a state in Turn 3 where P1 has R-SEARCH in hand and P2 has
        // B-TRIG on top of face-down Life.
        final startState = GameState(
          matchId: 'match-real-prompts',
          turnNumber: 3,
          firstPlayer: .p1,
          activePlayer: .p1,
          phase: .main,
          p1: PlayerBoardState(
            seat: .p1,
            leader: CardInstance(instanceId: 'p1_leader', cardId: 'R-L01'),
            characters: const [],
            activeEnergy: 3,
            restedEnergy: 0,
            energyDeck: 7,
            deck: [
              CardInstance(instanceId: 'p1_d0', cardId: 'R-C09'),
              CardInstance(instanceId: 'p1_d1', cardId: 'R-C10'),
              CardInstance(instanceId: 'p1_d2', cardId: 'R-C11'),
            ],
            hand: [CardInstance(instanceId: 'p1_h0', cardId: 'R-SEARCH')],
            life: [CardInstance(instanceId: 'p1_l0', cardId: 'R-C12')],
            trash: const [],
          ),
          p2: PlayerBoardState(
            seat: .p2,
            leader: CardInstance(instanceId: 'p2_leader', cardId: 'B-L01'),
            characters: const [],
            activeEnergy: 2,
            restedEnergy: 0,
            energyDeck: 8,
            deck: [CardInstance(instanceId: 'p2_d0', cardId: 'B-C08')],
            hand: const [],
            life: [CardInstance(instanceId: 'p2_l0', cardId: 'B-TRIG')],
            trash: const [],
          ),
          rngState: 42,
          sequence: 10,
        );

        // 1) Play R-SEARCH -> opens SelectFromRevealedPrompt for P1.
        final afterSearch = engine
            .applyAction(
              startState,
              .p1,
              const PlayCardAction(handInstanceId: 'p1_h0'),
            )
            .valueOrNull!;
        expect(afterSearch.pendingPrompt, isA<SelectFromRevealedPrompt>());

        final p1SearchWire = jsonEncode(
          projectGameState(afterSearch, .p1).toJson(),
        );
        final p2SearchWire = jsonEncode(
          projectGameState(afterSearch, .p2).toJson(),
        );
        final specSearchWire = jsonEncode(
          projectGameState(afterSearch, .spectator).toJson(),
        );
        expect(p1SearchWire, contains('R-C09'));
        expect(p2SearchWire, isNot(contains('R-C09')));
        expect(p2SearchWire, isNot(contains('R-C10')));
        expect(p2SearchWire, isNot(contains('R-C11')));
        expect(specSearchWire, isNot(contains('R-C09')));

        // Resolve search (take nothing) so P1 can attack P2 Leader.
        final afterResolveSearch = engine
            .applyAction(afterSearch, .p1, const SelectRevealedCardAction())
            .valueOrNull!;
        final afterAttack = engine
            .applyAction(
              afterResolveSearch,
              .p1,
              const DeclareAttackAction(
                attackerInstanceId: 'p1_leader',
                targetInstanceId: 'p2_leader',
              ),
            )
            .valueOrNull!;
        // P2 has no blocker, so battle jumps straight to counter step -> pass.
        final afterPassCounter = engine
            .applyAction(afterAttack, .p2, const PassCounterStepAction())
            .valueOrNull!;
        expect(afterPassCounter.pendingPrompt, isA<LifeTriggerPrompt>());

        final p2TrigView = projectGameState(afterPassCounter, .p2);
        final p1TrigView = projectGameState(afterPassCounter, .p1);
        final specTrigView = projectGameState(afterPassCounter, .spectator);

        expect(p2TrigView.pendingPrompt, isA<VisiblePrompt>());
        expect(jsonEncode(p2TrigView.toJson()), contains('B-TRIG'));

        expect(
          p1TrigView.pendingPrompt,
          const WaitingOnOpponentPrompt(player: .p2),
        );
        expect(jsonEncode(p1TrigView.toJson()), isNot(contains('B-TRIG')));

        expect(
          specTrigView.pendingPrompt,
          const WaitingOnOpponentPrompt(player: .p2),
        );
        expect(jsonEncode(specTrigView.toJson()), isNot(contains('B-TRIG')));
      },
    );
  });

  group('ReplayRecord and replayToStep', () {
    test('keeps checkpoints that are in the match, in order', () {
      final deck = DeckList(name: 'Any', leaderId: 'L', mainDeck: const []);
      final record = ReplayRecord(
        matchId: 'm',
        packVersion: '1',
        seed: 1,
        p1Deck: deck,
        p2Deck: deck,
        actions: const [
          ReplayActionEntry(seq: 1, actor: .p1, action: ConcedeAction()),
        ],
      );
      expect(record.checkpoints, isEmpty);
      expect(record.toJson(), isNot(contains('checkpoints')));
      final marked = record.withCheckpoints([1, 2, 0, -1, 1]);
      expect(marked.checkpoints, [0, 1]);
      expect(marked.actions, record.actions);
      final json = jsonDecode(jsonEncode(marked.toJson()));
      expect(ReplayRecord.fromJson(json as Map<String, Object?>).checkpoints, [
        0,
        1,
      ]);
      expect(
        () => ReplayRecord.fromJson({
          ...record.toJson(),
          'checkpoints': ['x'],
        }),
        throwsA(isA<TypeError>()),
      );
    });

    test('reproduces exact GameState at step 0, mid-game, and end-game', () {
      final catalog = _buildTestCatalog();
      final engine = GameEngine(catalog);
      final p1Deck = _buildRedDeck();
      final p2Deck = _buildBlueDeck();
      const seed = 20261224;

      var state = engine
          .createMatch(
            matchId: 'match-replay-1',
            p1Deck: p1Deck,
            p2Deck: p2Deck,
            seed: seed,
          )
          .valueOrNull!;

      final snapshots = <GameState>[state];
      final entries = <ReplayActionEntry>[];

      void step(PlayerSeat actor, GameAction action) {
        final result = engine.applyAction(state, actor, action);
        expect(
          result.isOk,
          isTrue,
          reason: 'Action $action by $actor failed: ${result.errorOrNull}',
        );
        state = result.valueOrNull!;
        entries.add(
          ReplayActionEntry(seq: state.sequence, actor: actor, action: action),
        );
        snapshots.add(state);
      }

      // Setup: choose turn order (roll winner goes first).
      final decider = state.pendingPrompt!.player;
      step(decider, const ChooseTurnOrderAction(goFirst: true));

      // First player mulligans, second player keeps.
      final first = state.firstPlayer;
      final second = first.opponent;
      step(first, const MulliganAction(keepHand: false));
      step(second, const MulliganAction(keepHand: true));

      // Turn 1 (first player): attach 1 Energy to leader, then end turn.
      step(
        first,
        AttachEnergyAction(
          targetInstanceId: state.boardOf(first).leader.instanceId,
        ),
      );
      step(first, const EndMainPhaseAction());

      // Turn 2 (second player): attach 1 Energy to leader, then end turn.
      step(
        second,
        AttachEnergyAction(
          targetInstanceId: state.boardOf(second).leader.instanceId,
        ),
      );
      step(second, const EndMainPhaseAction());

      // Turn 3 (first player): declare attack on opponent's Leader.
      step(
        first,
        DeclareAttackAction(
          attackerInstanceId: state.boardOf(first).leader.instanceId,
          targetInstanceId: state.boardOf(second).leader.instanceId,
        ),
      );
      if (state.battle?.step == .block) {
        step(second, const DeclareBlockerAction());
      }
      if (state.battle?.step == .counter) {
        step(second, const PassCounterStepAction());
      }
      if (state.pendingPrompt is LifeTriggerPrompt) {
        step(second, const ResolveLifeTriggerAction(activateTrigger: false));
      }

      // End game cleanly via Concede.
      step(second, const ConcedeAction());
      expect(state.isGameOver, isTrue);
      expect(state.winner, first);
      expect(state.endReason, EndReason.concede);

      final record = ReplayRecord(
        matchId: 'match-replay-1',
        packVersion: catalog.manifest.version,
        seed: seed,
        p1Deck: p1Deck,
        p2Deck: p2Deck,
        actions: entries,
      );

      // Round-trip the entire ReplayRecord through JSON wire format.
      final roundTripped = ReplayRecord.fromJson(
        jsonDecode(jsonEncode(record.toJson())) as Map<String, Object?>,
      );
      expect(roundTripped.matchId, record.matchId);
      expect(roundTripped.packVersion, record.packVersion);
      expect(roundTripped.seed, record.seed);
      expect(roundTripped.actions.length, record.actions.length);

      // Step 0: exact match with initial createMatch state.
      final step0 = replayToStep(catalog, roundTripped, 0).valueOrNull!;
      _expectStatesEqual(step0, snapshots[0]);

      // Mid-game: exact match across every intermediate step.
      for (var s = 1; s < entries.length; s++) {
        final midState = replayToStep(catalog, roundTripped, s).valueOrNull!;
        _expectStatesEqual(midState, snapshots[s]);
      }

      // End-game: exact match with final game-over state.
      final endState = replayToStep(
        catalog,
        roundTripped,
        entries.length,
      ).valueOrNull!;
      _expectStatesEqual(endState, snapshots.last);
      expect(endState.isGameOver, isTrue);
    });

    test('throws RangeError for out-of-bounds stepCount', () {
      final catalog = _buildTestCatalog();
      final record = ReplayRecord(
        matchId: 'match-bounds',
        packVersion: '1.0.0',
        seed: 1,
        p1Deck: _buildRedDeck(),
        p2Deck: _buildBlueDeck(),
        actions: const [],
      );

      expect(() => replayToStep(catalog, record, -1), throwsRangeError);
      expect(() => replayToStep(catalog, record, 1), throwsRangeError);
    });

    test('returns EngineErr if an action in the replay is illegal', () {
      final catalog = _buildTestCatalog();
      final record = ReplayRecord(
        matchId: 'match-illegal',
        packVersion: '1.0.0',
        seed: 1,
        p1Deck: _buildRedDeck(),
        p2Deck: _buildBlueDeck(),
        actions: const [
          ReplayActionEntry(seq: 1, actor: .p1, action: EndMainPhaseAction()),
        ],
      );

      final result = replayToStep(catalog, record, 1);
      expect(result.isOk, isFalse);
      expect(result.errorOrNull, isNotNull);
    });
  });
}

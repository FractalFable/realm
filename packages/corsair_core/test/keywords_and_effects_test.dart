import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

CardCatalog _buildCatalog() {
  final cards = <CardDefinition>[
    CardDefinition(
      id: 'K-L1',
      name: 'Captain One',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 4,
      abilities: const [
        CardAbility(
          id: 'cond_opt',
          trigger: .activateMain,
          oncePerTurn: true,
          conditions: [HandAtMostCondition(1)],
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-L2',
      name: 'Captain Two',
      type: .leader,
      colors: const {.blue},
      power: 5000,
      life: 4,
    ),
    CardDefinition(
      id: 'K-EVASIVE',
      name: 'Cloud Runner',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 4000,
      keywords: const {.evasive},
    ),
    CardDefinition(
      id: 'K-STEADFAST',
      name: 'Iron Bastion',
      type: .character,
      colors: const {.blue},
      cost: 3,
      power: 3000,
      keywords: const {.steadfast},
    ),
    CardDefinition(
      id: 'K-BLOCKER',
      name: 'Shield Wall',
      type: .character,
      colors: const {.blue},
      cost: 2,
      power: 3000,
      keywords: const {.blocker},
    ),
    CardDefinition(
      id: 'K-KO-DRAW',
      name: 'Signal Scout',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      abilities: const [
        CardAbility(
          id: 'ko_draw',
          trigger: .onKO,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-KO-PROMPT',
      name: 'Beacon Officer',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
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
      id: 'K-ONPLAY-DRAW',
      name: 'Courier',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 2000,
      abilities: const [
        CardAbility(
          id: 'op_draw',
          trigger: .onPlay,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-BIG',
      name: 'Galleon',
      type: .character,
      colors: const {.red},
      cost: 6,
      power: 8000,
    ),
    CardDefinition(
      id: 'K-WIPE',
      name: 'Storm Front',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'wipe',
          trigger: .onPlay,
          effects: [
            KoAllEffect(
              target: TargetFilter(owner: .any, zone: .character),
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-SPOT-KO',
      name: 'Harpoon',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'spot',
          trigger: .onPlay,
          effects: [
            KoTargetEffect(
              target: TargetFilter(owner: .opponent, zone: .character),
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-GRANT-EV',
      name: 'Fog Veil',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'grant_ev',
          trigger: .onPlay,
          effects: [
            GrantKeywordEffect(
              target: TargetFilter(owner: .self, zone: .leaderOrCharacter),
              keyword: .evasive,
              duration: .thisTurn,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-GRANT-BATTLE',
      name: 'Quick Feint',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'grant_b',
          trigger: .onPlay,
          effects: [
            GrantKeywordEffect(
              target: TargetFilter(owner: .self, zone: .leader),
              keyword: .evasive,
              duration: .thisBattle,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-GRANT-NEXT',
      name: 'Ward Seal',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'grant_n',
          trigger: .onPlay,
          effects: [
            GrantKeywordEffect(
              target: TargetFilter(owner: .self, zone: .leader),
              keyword: .steadfast,
              duration: .untilStartOfNextTurn,
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-RETURN',
      name: 'Salvage Crew',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'ret',
          trigger: .onPlay,
          effects: [
            ReturnFromTrashEffect(
              target: TargetFilter(
                owner: .self,
                zone: .trash,
                cardTypes: {.character},
              ),
            ),
          ],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-REANIMATE',
      name: 'Recall Call',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'play_t',
          trigger: .onPlay,
          effects: [PlayFromTrashEffect(maxCost: 3)],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-LOOT',
      name: 'Chart Course',
      type: .event,
      colors: const {.red},
      cost: 1,
      abilities: const [
        CardAbility(
          id: 'loot',
          trigger: .onPlay,
          effects: [DrawThenTrashEffect(drawCount: 2, trashCount: 2)],
        ),
      ],
    ),
    CardDefinition(
      id: 'K-VAN',
      name: 'Deckhand',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      counter: 1000,
    ),
    CardDefinition(
      id: 'K-BLUE-VAN',
      name: 'Sailor',
      type: .character,
      colors: const {.blue},
      cost: 1,
      power: 2000,
      counter: 1000,
    ),
  ];
  return CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'KTEST',
      name: 'Keyword Test',
      version: '1.0.0',
      cards: cards,
    ),
  );
}

GameState _state({
  List<CardInstance> p1Chars = const [],
  List<CardInstance> p2Chars = const [],
  List<CardInstance> p1Hand = const [],
  List<CardInstance> p1Trash = const [],
  List<CardInstance>? p1Deck,
  List<CardInstance> p1Life = const [],
  List<CardInstance> p2Life = const [],
  int p1Energy = 5,
}) => GameState(
  matchId: 'ktest',
  turnNumber: 3,
  firstPlayer: .p1,
  activePlayer: .p1,
  phase: .main,
  rngState: 123,
  sequence: 5,
  p1: PlayerBoardState(
    seat: .p1,
    leader: CardInstance(instanceId: 'p1_leader', cardId: 'K-L1'),
    characters: p1Chars,
    activeEnergy: p1Energy,
    restedEnergy: 0,
    energyDeck: 10 - p1Energy,
    deck:
        p1Deck ??
        [
          for (var i = 0; i < 10; i++)
            CardInstance(instanceId: 'p1_d$i', cardId: 'K-VAN'),
        ],
    hand: p1Hand,
    life: p1Life,
    trash: p1Trash,
  ),
  p2: PlayerBoardState(
    seat: .p2,
    leader: CardInstance(instanceId: 'p2_leader', cardId: 'K-L2'),
    characters: p2Chars,
    activeEnergy: 5,
    restedEnergy: 0,
    energyDeck: 5,
    deck: [
      for (var i = 0; i < 10; i++)
        CardInstance(instanceId: 'p2_d$i', cardId: 'K-BLUE-VAN'),
    ],
    hand: const [],
    life: p2Life,
    trash: const [],
  ),
);

void main() {
  group('New keywords and EffectSteps', () {
    test('JSON round-trips evasive, steadfast, and all 5 new EffectSteps', () {
      expect(CardKeyword.fromName('evasive'), CardKeyword.evasive);
      expect(CardKeyword.fromName('steadfast'), CardKeyword.steadfast);
      const filter = TargetFilter(owner: .any, zone: .character);
      const steps = <EffectStep>[
        KoAllEffect(target: filter),
        GrantKeywordEffect(
          target: filter,
          keyword: .evasive,
          duration: .thisTurn,
        ),
        ReturnFromTrashEffect(
          target: TargetFilter(owner: .self, zone: .trash),
          maxTargets: 2,
        ),
        PlayFromTrashEffect(
          maxCost: 3,
          requiredTrait: 'Crew',
          requiredColor: .red,
        ),
        DrawThenTrashEffect(drawCount: 2, trashCount: 1),
      ];
      for (final step in steps) {
        final encoded = step.toJson();
        expect(EffectStep.fromJson(encoded).toJson(), encoded);
        expect(jsonEncode(encoded).contains('don'), isFalse);
      }
    });

    test('koAll orders simultaneous onKO triggers, pauses mid-queue, and spares steadfast', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      final s = _state(
        p1Hand: [CardInstance(instanceId: 'w1', cardId: 'K-WIPE')],
        p1Chars: [
          CardInstance(instanceId: 'p1_c0', cardId: 'K-KO-PROMPT'),
          CardInstance(instanceId: 'p1_c1', cardId: 'K-KO-DRAW'),
          CardInstance(instanceId: 'p1_sf', cardId: 'K-STEADFAST'),
        ],
        p2Chars: [
          CardInstance(instanceId: 'p2_sf', cardId: 'K-STEADFAST'),
          CardInstance(instanceId: 'p2_c0', cardId: 'K-KO-DRAW'),
        ],
      );

      final asked = engine
          .applyAction(s, .p1, const PlayCardAction(handInstanceId: 'w1'))
          .valueOrNull!;
      final order = asked.pendingPrompt! as ConfirmAbilityPrompt;
      expect(order.all.map((t) => t.sourceInstanceId), ['p1_c0', 'p1_c1']);
      final paused = engine
          .applyAction(
            asked,
            .p1,
            const ConfirmAbilityAction(use: true, index: 0),
          )
          .valueOrNull!;
      // steadfast survives koAll on both boards!
      expect(paused.p1.characters.map((c) => c.instanceId), ['p1_sf']);
      expect(paused.p2.characters.map((c) => c.instanceId), ['p2_sf']);
      // p1_c0 (prompt) pauses first; p1_c1 and p2_c0 stay queued in exact order.
      expect(paused.pendingPrompt, isA<SelectTargetsPrompt>());
      expect(paused.pendingTriggers.map((t) => t.sourceInstanceId).toList(), [
        'p1_c1',
        'p2_c0',
      ]);

      final done = engine
          .applyAction(
            paused,
            .p1,
            SelectTargetsAction(targetInstanceIds: const ['p1_leader']),
          )
          .valueOrNull!;
      expect(done.pendingTriggers, isEmpty);
      expect(done.p1.hand.length, 1);
      expect(done.p2.hand.length, 1);
      expect(done.p2.characters.map((c) => c.instanceId), ['p2_sf']);
    });

    test('steadfast resists koTarget effect but is KO-able by battle', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      final s = _state(
        p1Hand: [CardInstance(instanceId: 'sp', cardId: 'K-SPOT-KO')],
        p2Chars: [
          CardInstance(
            instanceId: 'p2_sf',
            cardId: 'K-STEADFAST',
            rested: true,
          ),
        ],
      );
      // Spot K.O. cannot target steadfast.
      final afterSpot = engine
          .applyAction(s, .p1, const PlayCardAction(handInstanceId: 'sp'))
          .valueOrNull!;
      expect(afterSpot.p2.characters.length, 1);

      // Battle K.O. destroys steadfast normally.
      final atk = engine
          .applyAction(
            afterSpot,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'p1_leader',
              targetInstanceId: 'p2_sf',
            ),
          )
          .valueOrNull!;
      final afterBattle = engine
          .applyAction(atk, .p2, const PassCounterStepAction())
          .valueOrNull!;
      expect(afterBattle.p2.characters, isEmpty);
    });

    test('evasive (printed and granted) bypasses active blocker', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      final s = _state(
        p1Chars: [
          CardInstance(instanceId: 'ev', cardId: 'K-EVASIVE', turnPlayed: 1),
        ],
        p2Chars: [CardInstance(instanceId: 'blk', cardId: 'K-BLOCKER')],
      );
      final atk = engine
          .applyAction(
            s,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'ev',
              targetInstanceId: 'p2_leader',
            ),
          )
          .valueOrNull!;
      // Skips block step straight to counter!
      expect(atk.battle!.step, BattleStep.counter);

      // Grant evasive to leader and verify it also skips block step.
      final s2 = _state(
        p1Hand: [CardInstance(instanceId: 'gv', cardId: 'K-GRANT-EV')],
        p1Chars: [CardInstance(instanceId: 'p1_van', cardId: 'K-VAN')],
        p2Chars: [CardInstance(instanceId: 'blk', cardId: 'K-BLOCKER')],
        p2Life: [CardInstance(instanceId: 'p2_l0', cardId: 'K-BLUE-VAN')],
      );
      final granted = engine
          .applyAction(s2, .p1, const PlayCardAction(handInstanceId: 'gv'))
          .valueOrNull!;
      final pickLeader = engine
          .applyAction(
            granted,
            .p1,
            SelectTargetsAction(targetInstanceIds: const ['p1_leader']),
          )
          .valueOrNull!;
      expect(
        pickLeader.hasKeyword(pickLeader.p1.leader, .evasive, catalog),
        isTrue,
      );
      final leaderAtk = engine
          .applyAction(
            pickLeader,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'p1_leader',
              targetInstanceId: 'p2_leader',
            ),
          )
          .valueOrNull!;
      expect(leaderAtk.battle!.step, BattleStep.counter);

      // After end of turn, thisTurn keywordModifier expires.
      final afterCounter = engine
          .applyAction(leaderAtk, .p2, const PassCounterStepAction())
          .valueOrNull!;
      final nextTurn = engine
          .applyAction(afterCounter, .p1, const EndMainPhaseAction())
          .valueOrNull!;
      expect(
        nextTurn.hasKeyword(nextTurn.p1.leader, .evasive, catalog),
        isFalse,
      );

      // thisBattle expires at battle cleanup; untilStartOfNextTurn survives enemy turn.
      final s3 = _state(
        p1Hand: [
          CardInstance(instanceId: 'gb', cardId: 'K-GRANT-BATTLE'),
          CardInstance(instanceId: 'gn', cardId: 'K-GRANT-NEXT'),
        ],
        p2Chars: [CardInstance(instanceId: 'blk', cardId: 'K-BLOCKER')],
        p2Life: [CardInstance(instanceId: 'p2_l1', cardId: 'K-BLUE-VAN')],
      );
      final b1 = engine
          .applyAction(s3, .p1, const PlayCardAction(handInstanceId: 'gb'))
          .valueOrNull!;
      final b2 = engine
          .applyAction(b1, .p1, const PlayCardAction(handInstanceId: 'gn'))
          .valueOrNull!;
      expect(b2.hasKeyword(b2.p1.leader, .evasive, catalog), isTrue);
      expect(b2.hasKeyword(b2.p1.leader, .steadfast, catalog), isTrue);
      final bAtk = engine
          .applyAction(
            b2,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'p1_leader',
              targetInstanceId: 'p2_leader',
            ),
          )
          .valueOrNull!;
      final bDone = engine
          .applyAction(bAtk, .p2, const PassCounterStepAction())
          .valueOrNull!;
      expect(bDone.hasKeyword(bDone.p1.leader, .evasive, catalog), isFalse);
      expect(bDone.hasKeyword(bDone.p1.leader, .steadfast, catalog), isTrue);
      final p2Turn = engine
          .applyAction(bDone, .p1, const EndMainPhaseAction())
          .valueOrNull!;
      expect(p2Turn.hasKeyword(p2Turn.p1.leader, .steadfast, catalog), isTrue);
      final p1Again = engine
          .applyAction(p2Turn, .p2, const EndMainPhaseAction())
          .valueOrNull!;
      expect(
        p1Again.hasKeyword(p1Again.p1.leader, .steadfast, catalog),
        isFalse,
      );
    });

    test('returnFromTrash, playFromTrash (maxCost + onPlay + full board)', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      final s = _state(
        p1Hand: [
          CardInstance(instanceId: 'r1', cardId: 'K-RETURN'),
          CardInstance(instanceId: 'p1', cardId: 'K-REANIMATE'),
        ],
        p1Trash: [
          CardInstance(instanceId: 't_cheap', cardId: 'K-ONPLAY-DRAW'),
          CardInstance(instanceId: 't_big', cardId: 'K-BIG'),
        ],
      );
      final ret = engine
          .applyAction(s, .p1, const PlayCardAction(handInstanceId: 'r1'))
          .valueOrNull!;
      final afterRet = engine
          .applyAction(
            ret,
            .p1,
            SelectTargetsAction(targetInstanceIds: const ['t_big']),
          )
          .valueOrNull!;
      expect(afterRet.p1.hand.any((c) => c.instanceId == 't_big'), isTrue);

      // playFromTrash auto-plays the only eligible maxCost <= 3 character and triggers its onPlay draw.
      final afterPlay = engine
          .applyAction(
            afterRet,
            .p1,
            const PlayCardAction(handInstanceId: 'p1'),
          )
          .valueOrNull!;
      expect(afterPlay.p1.characters.map((c) => c.instanceId), ['t_cheap']);
      expect(afterPlay.p1.hand.any((c) => c.instanceId == 'p1_d0'), isTrue);

      // On a full board, one of the 5 Characters makes room.
      final full = _state(
        p1Hand: [CardInstance(instanceId: 'p1', cardId: 'K-REANIMATE')],
        p1Trash: [CardInstance(instanceId: 't_cheap', cardId: 'K-ONPLAY-DRAW')],
        p1Chars: [
          for (var i = 0; i < 5; i++)
            CardInstance(instanceId: 'c$i', cardId: 'K-VAN'),
        ],
      );
      final afterFull = engine
          .applyAction(full, .p1, const PlayCardAction(handInstanceId: 'p1'))
          .valueOrNull!;
      final room = afterFull.pendingPrompt! as SelectTargetsPrompt;
      expect(room.candidateInstanceIds, ['c0', 'c1', 'c2', 'c3', 'c4']);
      expect(room.minTargets, 1);
      final done = engine
          .applyAction(
            afterFull,
            .p1,
            SelectTargetsAction(targetInstanceIds: const ['c1']),
          )
          .valueOrNull!;
      expect(done.p1.characters.map((c) => c.instanceId), [
        'c0',
        'c2',
        'c3',
        'c4',
        't_cheap',
      ]);
      expect(done.p1.trash.map((c) => c.instanceId), ['p1', 'c1']);
      expect(done.p1.hand.single.instanceId, 'p1_d0', reason: '[On Play]');
    });

    test('drawThenTrash prompts with redacted projection, handles multi-trash, and decks out', () {
      final catalog = _buildCatalog();
      final engine = GameEngine(catalog);
      final s = _state(
        p1Hand: [CardInstance(instanceId: 'l1', cardId: 'K-LOOT')],
      );
      final paused = engine
          .applyAction(s, .p1, const PlayCardAction(handInstanceId: 'l1'))
          .valueOrNull!;
      expect(paused.pendingPrompt, isA<SelectTargetsPrompt>());
      expect(
        projectGameState(paused, .p2).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      expect(
        projectGameState(paused, .spectator).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      final legal = engine.legalActions(paused, .p1);
      expect(legal, isNotEmpty);
      final done = engine.applyAction(paused, .p1, legal.first).valueOrNull!;
      expect(done.p1.hand, isEmpty);
      expect(done.p1.trash.length, 3); // l1 + 2 trashed

      // Deck-out during drawThenTrash ends match immediately without prompt.
      final thin = _state(
        p1Hand: [CardInstance(instanceId: 'l1', cardId: 'K-LOOT')],
        p1Deck: [CardInstance(instanceId: 'only', cardId: 'K-VAN')],
      );
      final deckedOut = engine
          .applyAction(thin, .p1, const PlayCardAction(handInstanceId: 'l1'))
          .valueOrNull!;
      expect(deckedOut.isGameOver, isTrue);
      expect(deckedOut.endReason, EndReason.deckOut);
      expect(deckedOut.pendingPrompt, isNull);
    });

    test(
      'oncePerTurn with conditions does not consume usage when condition fails',
      () {
        final catalog = _buildCatalog();
        final engine = GameEngine(catalog);
        final blocked = _state(
          p1Hand: [
            CardInstance(instanceId: 'h1', cardId: 'K-VAN'),
            CardInstance(instanceId: 'h2', cardId: 'K-VAN'),
          ],
        );
        final fail = engine.applyAction(
          blocked,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_leader',
            abilityId: 'cond_opt',
          ),
        );
        expect(fail.isOk, isFalse);

        // Now condition is met (hand length 1) -> succeeds once, then blocked second time.
        final met = _state(
          p1Hand: [CardInstance(instanceId: 'h1', cardId: 'K-VAN')],
        );
        final ok = engine.applyAction(
          met,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_leader',
            abilityId: 'cond_opt',
          ),
        );
        expect(ok.isOk, isTrue);
        final second = engine.applyAction(
          ok.valueOrNull!,
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_leader',
            abilityId: 'cond_opt',
          ),
        );
        expect(second.isOk, isFalse);
      },
    );

    test('SoloBot picks lowest hand card for drawThenTrash and replays deterministically', () {
      final catalog = _buildCatalog();
      final bot = SoloBot(catalog);
      final trashState =
          _state(
            p1Hand: [
              CardInstance(instanceId: 'weak', cardId: 'K-VAN'),
              CardInstance(instanceId: 'strong', cardId: 'K-BIG'),
              CardInstance(instanceId: 'ev', cardId: 'K-EVASIVE'),
            ],
          ).copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: .p1,
              sourceInstanceId: 'p1_leader',
              abilityId: 'loot',
              candidateInstanceIds: const ['weak', 'strong', 'ev'],
              minTargets: 1,
              maxTargets: 1,
              pendingEffect: const DrawThenTrashEffect(
                drawCount: 1,
                trashCount: 1,
              ),
            ),
          );
      final pick = bot.chooseAction(trashState, .p1) as SelectTargetsAction;
      expect(pick.targetInstanceIds, ['weak']);

      // Determinism + ReplayRecord round-trip with starter catalog.
      final starter = buildStarterCatalog();
      final se = GameEngine(starter);
      final sb = SoloBot(starter);
      final d1 = buildStarterDeck(.red);
      final d2 = buildStarterDeck(.blue);
      var s1 = se
          .createMatch(matchId: 'det', p1Deck: d1, p2Deck: d2, seed: 777)
          .valueOrNull!;
      var s2 = se
          .createMatch(matchId: 'det', p1Deck: d1, p2Deck: d2, seed: 777)
          .valueOrNull!;
      final actions = <ReplayActionEntry>[];
      for (var i = 0; i < 60 && !s1.isGameOver; i++) {
        final actor =
            s1.pendingPrompt?.player ??
            s1.battle?.defenderSeat ??
            s1.activePlayer;
        final a = sb.chooseAction(s1, actor);
        s1 = se.applyAction(s1, actor, a).valueOrNull!;
        s2 = se.applyAction(s2, actor, a).valueOrNull!;
        actions.add(
          ReplayActionEntry(seq: s1.sequence, actor: actor, action: a),
        );
      }
      expect(
        jsonEncode(projectGameState(s1, .p1).toJson()),
        jsonEncode(projectGameState(s2, .p1).toJson()),
      );
      final record = ReplayRecord(
        matchId: 'det',
        packVersion: '1.0.0',
        seed: 777,
        p1Deck: d1,
        p2Deck: d2,
        actions: actions,
      );
      final decoded = ReplayRecord.fromJson(
        jsonDecode(jsonEncode(record.toJson())) as Map<String, Object?>,
      );
      final replayed = replayToStep(starter, decoded, decoded.actions.length);
      expect(replayed.isOk, isTrue);
      expect(
        jsonEncode(projectGameState(replayed.valueOrNull!, .p2).toJson()),
        jsonEncode(projectGameState(s1, .p2).toJson()),
      );
    });
  });
}

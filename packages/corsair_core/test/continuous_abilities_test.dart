import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

CardDefinition _character(
  String id, {
  int cost = 2,
  int power = 4000,
  List<String> traits = const [],
  Set<CardKeyword> keywords = const {},
  List<CardAbility> abilities = const [],
}) => CardDefinition(
  id: id,
  name: 'Card $id',
  type: .character,
  colors: const {.red},
  cost: cost,
  power: power,
  traits: traits,
  keywords: keywords,
  abilities: abilities,
);

CardAbility _always(
  List<EffectStep> effects, {
  List<AbilityCondition> conditions = const [],
  int energyRequired = 0,
}) => CardAbility(
  id: 'always',
  trigger: .continuous,
  conditions: conditions,
  energyRequired: energyRequired,
  effects: effects,
);

const _self = TargetFilter(owner: .self, zone: .character, onlySelf: true);

ModifyPowerEffect _power(int delta, [TargetFilter target = _self]) =>
    ModifyPowerEffect(target: target, delta: delta, duration: .continuous);

final _catalog = CardCatalog.fromManifest(
  CardPackManifest(
    packId: 'test',
    name: 'Test',
    version: '1',
    cards: [
      CardDefinition(
        id: 'LEAD',
        name: 'Test Captain',
        type: .leader,
        colors: const {.red},
        power: 5000,
        life: 4,
        traits: const ['Voyager'],
      ),
      _character('PLAIN'),
      _character(
        'WARD',
        abilities: [
          _always([
            const GrantKeywordEffect(
              target: TargetFilter(owner: .self, zone: .character),
              keyword: .steadfast,
              duration: .continuous,
            ),
          ]),
        ],
      ),
      CardDefinition(
        id: 'WIPE',
        name: 'Wipe',
        type: .event,
        colors: const {.red},
        cost: 0,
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
      _character('CREW', traits: ['Voyager']),
      _character(
        'GILDER',
        abilities: [
          _always([
            const ModifyCostEffect(
              target: _self,
              delta: 10,
              duration: .continuous,
            ),
          ]),
        ],
      ),
      _character(
        'ADMIRER',
        abilities: [
          _always(
            [_power(3000)],
            conditions: [
              const MatchingCardsCondition(
                filter: TargetFilter(
                  owner: .self,
                  zone: .character,
                  minCost: 12,
                ),
              ),
            ],
          ),
        ],
      ),
      _character(
        'BANNER',
        abilities: [
          _always([
            _power(
              1000,
              const TargetFilter(
                owner: .self,
                zone: .leaderOrCharacter,
                anyTraits: {'Voyager', 'Harbor'},
                excludeSelf: true,
              ),
            ),
          ]),
        ],
      ),
      _character(
        'GUARD',
        abilities: [
          _always(
            [
              _power(2000),
              const GrantKeywordEffect(
                target: _self,
                keyword: .blocker,
                duration: .continuous,
              ),
            ],
            conditions: const [OpponentTurnCondition()],
          ),
        ],
      ),
      _character(
        'RUNNER',
        abilities: [
          _always([
            const GrantKeywordEffect(
              target: _self,
              keyword: .rush,
              duration: .continuous,
            ),
          ], energyRequired: 1),
        ],
      ),
      _character(
        'BARGAIN',
        cost: 5,
        abilities: [
          _always(
            [
              const ModifyCostEffect(
                target: TargetFilter(owner: .self, zone: .hand, onlySelf: true),
                delta: -3,
                duration: .continuous,
              ),
            ],
            conditions: [
              const MatchingCardsCondition(
                filter: TargetFilter(
                  owner: .self,
                  zone: .leader,
                  names: {'Test Captain'},
                ),
                min: 1,
              ),
            ],
          ),
        ],
      ),
    ],
  ),
);

CardInstance _card(String cardId, {String? id, int energy = 0, int turn = 1}) =>
    CardInstance(
      instanceId: id ?? cardId.toLowerCase(),
      cardId: cardId,
      attachedEnergy: energy,
      turnPlayed: turn,
    );

PlayerBoardState _board(
  PlayerSeat seat, {
  List<CardInstance> characters = const [],
  List<CardInstance> hand = const [],
  int life = 4,
}) => PlayerBoardState(
  seat: seat,
  leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
  characters: characters,
  activeEnergy: 2,
  restedEnergy: 0,
  energyDeck: 8 - characters.fold(0, (sum, c) => sum + c.attachedEnergy),
  deck: [for (var i = 0; i < 20; i++) _card('PLAIN', id: '${seat.name}_d$i')],
  hand: hand,
  life: [for (var i = 0; i < life; i++) _card('PLAIN', id: '${seat.name}_l$i')],
  trash: const [],
);

GameState _state({
  List<CardInstance> own = const [],
  List<CardInstance> other = const [],
  List<CardInstance> hand = const [],
  PlayerSeat active = .p1,
  int life = 4,
}) => GameState(
  matchId: 'm',
  turnNumber: 5,
  firstPlayer: .p1,
  activePlayer: active,
  phase: .main,
  p1: _board(.p1, characters: own, hand: hand, life: life),
  p2: _board(.p2, characters: other),
  rngState: 1,
  sequence: 1,
);

int _powerOf(MatchView view, String id) {
  final (seat, card) = view.findInPlay(id)!;
  return view.effectivePower(seat, card, _catalog);
}

void main() {
  final engine = GameEngine(_catalog);

  group('continuous abilities', () {
    test('reach every matching card, and end when their card leaves', () {
      final state = _state(
        own: [_card('BANNER'), _card('CREW'), _card('PLAIN')],
        other: [_card('CREW', id: 'other')],
      );
      expect(_powerOf(state, 'p1_leader'), 6000);
      expect(_powerOf(state, 'crew'), 5000);
      expect(_powerOf(state, 'plain'), 4000);
      expect(_powerOf(state, 'banner'), 4000);
      expect(_powerOf(state, 'other'), 4000);

      final without = state.withBoard(
        .p1,
        state.p1.copyWith(characters: [_card('CREW')]),
      );
      expect(_powerOf(without, 'crew'), 4000);
    });

    test('two of the same card add up', () {
      final state = _state(
        own: [
          _card('BANNER'),
          _card('BANNER', id: 'second'),
          _card('CREW'),
        ],
      );
      expect(_powerOf(state, 'crew'), 6000);
    });

    test("work only on the opponent's turn if they say so", () {
      final guard = [_card('GUARD')];
      final own = _state(own: guard);
      final theirs = _state(own: guard, active: .p2);
      expect(_powerOf(own, 'guard'), 4000);
      expect(own.hasKeyword(guard.single, .blocker, _catalog), isFalse);
      expect(_powerOf(theirs, 'guard'), 6000);
      expect(theirs.grantedKeywords(guard.single, _catalog), {
        CardKeyword.blocker,
      });
    });

    test('a keyword from one lets the card block', () {
      var state = _state(
        own: [_card('GUARD')],
        other: [_card('PLAIN', id: 'attacker')],
        active: .p2,
      );
      state = engine
          .applyAction(
            state,
            .p2,
            const DeclareAttackAction(
              attackerInstanceId: 'attacker',
              targetInstanceId: 'p1_leader',
            ),
          )
          .valueOrNull!;
      expect(state.battle!.step, BattleStep.block);
      state = engine
          .applyAction(
            state,
            .p1,
            const DeclareBlockerAction(blockerInstanceId: 'guard'),
          )
          .valueOrNull!;
      state = engine
          .applyAction(state, .p1, const PassCounterStepAction())
          .valueOrNull!;
      // 6000 against 4000: the blocker survives.
      expect(state.findInPlay('guard'), isNotNull);
    });

    test('need the attached Energy that they ask for', () {
      bool canAttack(int energy) => engine
          .legalActions(
            _state(own: [_card('RUNNER', energy: energy, turn: 5)]),
            .p1,
          )
          .whereType<DeclareAttackAction>()
          .any((a) => a.attackerInstanceId == 'runner');
      expect(canAttack(0), isFalse);
      expect(canAttack(1), isTrue);
    });

    test('a card in hand can change its own cost', () {
      final state = _state(hand: [_card('BARGAIN')]);
      expect(state.effectiveCost(state.p1.hand.single, _catalog), 2);
      final played = engine.applyAction(
        state,
        .p1,
        const PlayCardAction(handInstanceId: 'bargain'),
      );
      expect(played.valueOrNull!.p1.restedEnergy, 2);
      final inPlay = played.valueOrNull!.findInPlay('bargain')!.$2;
      expect(played.valueOrNull!.effectiveCost(inPlay, _catalog), 5);
    });

    test('a player sees the same numbers as the server', () {
      final state = _state(
        own: [_card('BANNER'), _card('CREW'), _card('GUARD')],
        other: [_card('GUARD', id: 'far_guard')],
        hand: [_card('BARGAIN')],
      );
      for (final role in ViewerRole.values) {
        final seen = ProjectedGameState.fromJson(
          projectGameState(state, role).toJson(),
        );
        for (final id in ['p1_leader', 'crew', 'guard', 'far_guard']) {
          expect(_powerOf(seen, id), _powerOf(state, id), reason: '$role $id');
        }
      }
      final own = projectGameState(state, .p1);
      expect(own.effectiveCost(own.p1.visibleHand!.single, _catalog), 2);
    });
  });

  group('conditions', () {
    bool met(AbilityCondition condition, {GameState? state}) =>
        (state ?? _state(own: [_card('CREW')])).conditionsMet(
          .p1,
          [AbilityCondition.fromJson(condition.toJson())],
          _catalog,
          sourceInstanceId: 'crew',
        );

    test('count things of either player or both', () {
      expect(met(const CountCondition(of: .life, min: 4)), isTrue);
      expect(met(const CountCondition(of: .life, max: 3)), isFalse);
      expect(met(const CountCondition(of: .characters, min: 1, max: 1)), true);
      expect(
        met(const CountCondition(of: .characters, owner: .opponent, min: 1)),
        isFalse,
      );
      expect(
        met(const CountCondition(of: .life, owner: .any, min: 8, max: 8)),
        isTrue,
      );
      expect(met(const CountCondition(of: .energy, min: 2, max: 2)), isTrue);
    });

    test('compare with the opponent', () {
      const fewer = CompareCountCondition(of: .life, maxDifference: -1);
      expect(met(fewer), isFalse);
      expect(met(fewer, state: _state(life: 3)), isTrue);
    });

    test('look for cards, or for their absence', () {
      const leader = TargetFilter(
        owner: .self,
        zone: .leader,
        requiredTrait: 'Voyager',
      );
      expect(met(const MatchingCardsCondition(filter: leader, min: 1)), isTrue);
      expect(
        met(const MatchingCardsCondition(filter: leader, max: 0)),
        isFalse,
      );
      expect(
        AbilityCondition.fromJson({
          'kind': 'matching',
          'filter': leader.toJson(),
        }).toJson()['min'],
        1,
      );
    });

    test('know the turn and combine', () {
      expect(met(const YourTurnCondition()), isTrue);
      expect(met(const PlayedThisTurnCondition()), isFalse);
      expect(
        met(
          const PlayedThisTurnCondition(),
          state: _state(own: [_card('CREW', turn: 5)]),
        ),
        isTrue,
      );
      // The match is in turn 5.
      for (final (min, max, holds) in [
        (5, 5, true),
        (null, 4, false),
        (6, null, false),
      ]) {
        expect(met(TurnCondition(min: min, max: max)), holds);
      }
      expect(met(const AnyOfCondition([OpponentTurnCondition()])), isFalse);
      expect(
        met(
          const AnyOfCondition([OpponentTurnCondition(), YourTurnCondition()]),
        ),
        isTrue,
      );
    });
  });

  test('filters match by numbers, names, keywords, and rules text', () {
    final state = _state(
      own: [_card('PLAIN'), _card('CREW', energy: 1), _card('BANNER')],
    );
    List<String> find(TargetFilter filter) => state.findTargets(
      .p1,
      TargetFilter.fromJson(filter.toJson()),
      _catalog,
      sourceInstanceId: 'plain',
    );
    const zone = TargetZone.character;
    expect(find(const TargetFilter(owner: .self, zone: zone, minPower: 5000)), [
      'crew',
    ]);
    expect(
      find(const TargetFilter(owner: .self, zone: zone, minCost: 3)),
      isEmpty,
    );
    expect(
      find(
        const TargetFilter(
          owner: .self,
          zone: zone,
          excludedNames: {'Card CREW'},
        ),
      ),
      ['plain', 'banner'],
    );
    expect(
      find(const TargetFilter(owner: .self, zone: zone, withoutEffect: true)),
      ['plain', 'crew'],
    );
    expect(find(const TargetFilter(owner: .self, zone: zone, onlySelf: true)), [
      'plain',
    ]);
    expect(
      find(
        const TargetFilter(owner: .self, zone: zone, requiredKeyword: .blocker),
      ),
      isEmpty,
    );
  });

  test('one that asks for a cost sees what others add to it', () {
    expect(_powerOf(_state(own: [_card('ADMIRER')]), 'admirer'), 4000);
    // In any order on the table.
    for (final own in [
      [_card('ADMIRER'), _card('GILDER')],
      [_card('GILDER'), _card('ADMIRER')],
    ]) {
      expect(_powerOf(_state(own: own), 'admirer'), 7000);
    }
    final silenced = _state(own: [_card('ADMIRER'), _card('GILDER')]).copyWith(
      keywordModifiers: const [
        KeywordModifier(
          targetInstanceId: 'gilder',
          keyword: .silenced,
          duration: .thisTurn,
          sourceSeat: .p2,
        ),
      ],
    );
    expect(_powerOf(silenced, 'admirer'), 4000);
  });

  test("a change can last until the opponent's turn ends", () {
    var state = _state(own: [_card('PLAIN')]).copyWith(
      powerModifiers: const [
        StatModifier(
          targetInstanceId: 'plain',
          delta: 1000,
          duration: .untilEndOfOpponentTurn,
          sourceSeat: .p1,
        ),
      ],
    );
    state = engine
        .applyAction(state, .p1, const EndMainPhaseAction())
        .valueOrNull!;
    expect(_powerOf(state, 'plain'), 5000);
    state = engine
        .applyAction(state, .p2, const EndMainPhaseAction())
        .valueOrNull!;
    expect(_powerOf(state, 'plain'), 4000);
  });

  test("a change made in the opponent's turn ends with that turn", () {
    var state = _state(own: [_card('PLAIN')], active: .p2).copyWith(
      powerModifiers: const [
        StatModifier(
          targetInstanceId: 'plain',
          delta: 1000,
          duration: .untilEndOfOpponentTurn,
          sourceSeat: .p1,
        ),
      ],
    );
    state = engine
        .applyAction(state, .p2, const EndMainPhaseAction())
        .valueOrNull!;
    expect(_powerOf(state, 'plain'), 4000);
  });

  test('a continuous Steadfast keeps a card from a K.O. by effects', () {
    GameState afterWipe({required bool guarded}) => engine
        .applyAction(
          _state(
            own: [if (guarded) _card('WARD'), _card('PLAIN')],
            hand: [_card('WIPE')],
          ),
          .p1,
          const PlayCardAction(handInstanceId: 'wipe'),
        )
        .valueOrNull!;
    expect(afterWipe(guarded: false).findInPlay('plain'), isNull);
    expect(afterWipe(guarded: true).findInPlay('plain'), isNotNull);
  });

  test('a card with new abilities survives being written and read', () {
    final card = _character(
      'FULL',
      abilities: [
        _always(
          [_power(1000)],
          conditions: [
            const TurnCondition(min: 2),
            const CountCondition(of: .life, owner: .any, max: 3),
            const CompareCountCondition(of: .hand, maxDifference: -1),
            const MatchingCardsCondition(
              filter: TargetFilter(owner: .self, zone: .leader, names: {'A'}),
            ),
            const AnyOfCondition([
              YourTurnCondition(),
              PlayedThisTurnCondition(),
            ]),
          ],
        ),
      ],
    );
    final json = card.toJson();
    expect(CardDefinition.fromJson(json).toJson(), json);
  });

  test('a condition without a limit is refused, since it always holds', () {
    for (final json in [
      {'kind': 'turn', 'mn': 2},
      {'kind': 'count', 'of': 'life'},
      {'kind': 'compareCount', 'of': 'life'},
    ]) {
      expect(() => AbilityCondition.fromJson(json), throwsArgumentError);
    }
  });

  group('a card that the engine would play wrong is refused', () {
    void refused(
      String why,
      List<CardAbility> abilities, {
      CardType type = .character,
    }) => test(why, () {
      expect(
        () => CardDefinition(
          id: 'BAD',
          name: 'Bad',
          type: type,
          colors: const {.red},
          cost: type == .leader ? null : 1,
          power: type == .leader || type == .character ? 1000 : null,
          life: type == .leader ? 4 : null,
          abilities: abilities,
        ),
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'abilities'),
        ),
      );
    });
    CardAbility limited({
      List<AbilityCost> costs = const [],
      bool oncePerTurn = false,
      bool optional = false,
    }) => CardAbility(
      id: 'a',
      trigger: .continuous,
      effects: [_power(1000)],
      costs: costs,
      oncePerTurn: oncePerTurn,
      optional: optional,
    );
    refused('a continuous ability with a cost', [
      limited(costs: const [RestSelfCost()]),
    ]);
    refused('a continuous ability once per turn', [limited(oncePerTurn: true)]);
    refused('a continuous ability by choice', [limited(optional: true)]);
    const itselfInHand = TargetFilter(
      owner: .self,
      zone: .hand,
      onlySelf: true,
    );
    ModifyCostEffect cheaper(TargetFilter target) =>
        ModifyCostEffect(target: target, delta: -1, duration: .continuous);
    refused('a continuous change of cards in the trash', [
      _always([_power(1000, const TargetFilter(owner: .self, zone: .trash))]),
    ]);
    refused('a continuous power change in hand', [
      _always([_power(1000, itselfInHand)]),
    ]);
    refused('a continuous cost change of the hand of either player', [
      _always([cheaper(const TargetFilter(owner: .any, zone: .hand))]),
    ]);
    refused('a cost change in hand that needs attached Energy', [
      _always([cheaper(itselfInHand)], energyRequired: 1),
    ]);
    refused('a continuous ability of an Event', [
      _always([
        _power(1000, const TargetFilter(owner: .self, zone: .character)),
      ]),
    ], type: .event);
    refused('a Leader that means itself among the Characters', [
      _always([_power(1000)]),
    ], type: .leader);
    refused('a question when a fallen card was played', [
      const CardAbility(
        id: 'a',
        trigger: .onKO,
        conditions: [
          AnyOfCondition([PlayedThisTurnCondition()]),
        ],
        effects: [DrawCardsEffect(1)],
      ),
    ]);
    refused('a question when a card in hand was played', [
      _always(
        [cheaper(itselfInHand)],
        conditions: [
          const AnyOfCondition([PlayedThisTurnCondition()]),
        ],
      ),
    ]);
    refused('a question when a Leader was played', [
      _always(
        [_power(1000, const TargetFilter(owner: .self, zone: .character))],
        conditions: const [PlayedThisTurnCondition()],
      ),
    ], type: .leader);
    refused("a card that means itself among the opponent's", [
      _always([
        _power(
          1000,
          const TargetFilter(
            owner: .opponent,
            zone: .character,
            onlySelf: true,
          ),
        ),
      ]),
    ]);
    refused('a condition without a limit', [
      _always([_power(1000)], conditions: const [CountCondition(of: .life)]),
    ]);
    refused('a choice among no conditions', [
      const CardAbility(
        id: 'a',
        trigger: .onPlay,
        conditions: [AnyOfCondition([])],
        effects: [DrawCardsEffect(1)],
      ),
    ]);
    refused('a continuous ability that draws', [
      _always([const DrawCardsEffect(1)]),
    ]);
    refused('a continuous ability with a duration', [
      _always([
        const ModifyPowerEffect(target: _self, delta: 1, duration: .thisTurn),
      ]),
    ]);
    refused('another ability without a duration', [
      CardAbility(id: 'a', trigger: .onPlay, effects: [_power(1000)]),
    ]);
    refused('two abilities with one id', [
      const CardAbility(id: 'a', trigger: .onPlay, effects: []),
      const CardAbility(id: 'a', trigger: .onKO, effects: []),
    ]);
    refused('a condition on hidden cards', [
      const CardAbility(
        id: 'a',
        trigger: .onPlay,
        conditions: [
          MatchingCardsCondition(
            filter: TargetFilter(owner: .opponent, zone: .hand),
            min: 1,
          ),
        ],
        effects: [DrawCardsEffect(1)],
      ),
    ]);
  });
}

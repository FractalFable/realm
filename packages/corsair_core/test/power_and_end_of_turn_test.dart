import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _draw = [
  {'kind': 'draw', 'count': 1},
];
const _restSelf = [
  {'kind': 'restSelf'},
];

Map<String, Object?> _at(
  String zone, [
  String owner = 'self',
  Map<String, Object?> more = const {},
]) => {'owner': owner, 'zone': zone, ...more};

final _self = _at('character', 'self', {'onlySelf': true});

/// A Character called [id] that does [effects], for resting unless told
/// otherwise by [ability].
Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>>? effects,
  Map<String, Object?> ability = const {},
  int power = 5000,
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 1,
  'power': power,
  if (effects != null)
    'abilities': [
      {
        'id': 'a',
        'trigger': 'activateMain',
        if (!ability.containsKey('trigger')) 'costs': _restSelf,
        'effects': effects,
        ...ability,
      },
    ],
};

Map<String, Object?> _basePower(
  Map<String, Object?> target,
  int power, [
  Map<String, Object?> more = const {'duration': 'thisTurn'},
]) => {'kind': 'setBasePower', 'target': target, 'power': power, ...more};

Map<String, Object?> _power(
  Map<String, Object?> target,
  int delta, [
  Map<String, Object?> more = const {},
]) => {'kind': 'modifyPower', 'target': target, 'delta': delta, ...more};

final _pack = CardPackManifest.fromJson({
  'packId': 'test',
  'name': 'Test',
  'version': '1',
  'cards': [
    {..._card('LEAD'), 'type': 'leader', 'life': 4, 'cost': null},
    _card('PLAIN'),
    _card('GIANT', power: 9000),
    // Power.
    _card(
      'SHAPER',
      effects: [
        _basePower(_at('character', 'any'), 7000, {
          'duration': 'untilEndOfOpponentTurn',
        }),
      ],
    ),
    _card('SHRINKER', effects: [_basePower(_at('character', 'any'), 0)]),
    _card(
      'HUNTER',
      effects: [
        {
          'kind': 'koTarget',
          'target': _at('character', 'opponent', {'maxBasePower': 0}),
          'minTargets': 1,
        },
      ],
    ),
    _card(
      'TOTEM',
      effects: [_basePower(_at('leader'), 6000, const {})],
      ability: {'trigger': 'continuous'},
    ),
    _card(
      'GHOUL',
      effects: [
        _power(_self, 1000, {
          'per': {'of': 'trash', 'every': 2},
        }),
      ],
      ability: {'trigger': 'continuous'},
    ),
    _card(
      'CHORUS',
      effects: [
        _power(_at('character', 'opponent'), -1000, {
          'duration': 'thisTurn',
          'per': {'filter': _at('character')},
        }),
      ],
    ),
    _card(
      'DEBTOR',
      effects: _draw,
      ability: {
        'costs': [
          ..._restSelf,
          _power(_at('leader', 'self', {'mustBeActive': true}), -5000, {
            'duration': 'thisTurn',
          }),
        ],
      },
    ),
    _card(
      'ANCHOR',
      effects: const [],
      ability: {
        'trigger': 'insteadOfKo',
        'optional': true,
        'costs': [
          _power(_at('character'), -2000, {'duration': 'thisTurn'}),
        ],
      },
    ),
    _card(
      'SMASHER',
      effects: [
        {'kind': 'koTarget', 'target': _at('character', 'opponent')},
      ],
    ),
    _card(
      'HOPEFUL',
      effects: [
        {
          'kind': 'mayDo',
          'effects': [
            _power(_self, 1000, {
              'duration': 'thisTurn',
              'minTargets': 1,
              'per': {'of': 'trash'},
            }),
          ],
          'ifDone': _draw,
        },
      ],
    ),
    // Energy.
    _card(
      'STOKER',
      effects: _draw,
      ability: {
        'costs': [
          {
            'kind': 'restCards',
            'target': _at('field', 'self', {'mustBeActive': true}),
            'count': 2,
            'orEnergy': true,
          },
        ],
      },
    ),
    _card(
      'FREEZER',
      effects: [
        {
          'kind': 'restTarget',
          'target': _at('character', 'opponent', {'maxPower': 6000}),
          'maxTargets': 2,
          'orEnergy': true,
        },
      ],
    ),
    _card(
      'DAMPER',
      effects: [
        {'kind': 'restEnergyCards', 'owner': 'opponent', 'count': 2},
      ],
    ),
    _card(
      'SIPHON',
      effects: [
        {'kind': 'returnEnergy', 'owner': 'opponent', 'amount': 1},
      ],
    ),
    _card(
      'KEEPER',
      effects: _draw,
      ability: {'trigger': 'onEnergyReturned', 'by': 'opponentEffect'},
    ),
    _card(
      'BURNER',
      effects: _draw,
      ability: {
        'costs': [
          {'kind': 'returnEnergy', 'amount': 2, 'activeOnly': true},
        ],
      },
    ),
    // The end of the turn.
    _card(
      'REVIVER',
      effects: [
        {
          'kind': 'atEndOfTurn',
          'effects': [
            {'kind': 'playCard', 'target': _at('trash'), 'minTargets': 1},
          ],
        },
      ],
    ),
    _card(
      'WAKER',
      effects: [
        {
          'kind': 'atEndOfTurn',
          'effects': [
            {'kind': 'setActive', 'target': _self, 'minTargets': 1},
            ..._draw,
          ],
        },
      ],
    ),
    _card(
      'BOOMERANG',
      effects: [
        {
          'kind': 'atEndOfTurn',
          'effects': [
            {'kind': 'bounceToHand', 'target': _self, 'minTargets': 1},
          ],
        },
        {'kind': 'bounceToHand', 'target': _self, 'minTargets': 1},
      ],
    ),
    _card(
      'STRONG',
      effects: [
        _power(_self, 2000, {'duration': 'thisTurn', 'minTargets': 1}),
        {
          'kind': 'atEndOfTurn',
          'effects': [
            {
              'kind': 'conditional',
              'conditions': [
                {
                  'kind': 'matching',
                  'filter': {..._self, 'minPower': 7000},
                },
              ],
              'effects': _draw,
            },
          ],
        },
      ],
    ),
  ],
});
final _catalog = CardCatalog.fromManifest(_pack);
final _engine = GameEngine(_catalog);

CardInstance _own(String id) =>
    CardInstance(instanceId: id.toLowerCase(), cardId: id, turnPlayed: 1);

/// [cards] are in play for the first player, whose turn it is.
GameState _state(
  List<String> cards, {
  List<String> theirs = const [],
  int trash = 0,
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
    characters: [for (final id in seat == .p1 ? cards : theirs) _own(id)],
    hand: const [],
    activeEnergy: 5,
    restedEnergy: 0,
    energyDeck: 5,
    deck: [
      for (var i = 0; i < 10; i++)
        CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
    ],
    life: [
      for (var i = 0; i < 4; i++)
        CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
    ],
    trash: [
      for (var i = 0; i < trash; i++)
        CardInstance(instanceId: '${seat.name}_t$i', cardId: 'PLAIN'),
    ],
  );
  return GameState(
    matchId: 'm',
    turnNumber: 5,
    firstPlayer: .p1,
    activePlayer: .p1,
    phase: .main,
    p1: board(.p1),
    p2: board(.p2),
    rngState: 1,
    sequence: 1,
  );
}

GameState _do(GameState state, GameAction action) {
  final seat = state.pendingPrompt?.player ?? state.activePlayer;
  final result = _engine.applyAction(state, seat, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _use(GameState state, String id) =>
    _do(state, ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'));

GameState _choose(GameState state, String id) =>
    _do(state, SelectTargetsAction(targetInstanceIds: [id]));

/// Uses the ability of [id] on [target], whether that is asked or not.
GameState _aim(GameState state, String id, String target) {
  final next = _use(state, id);
  return next.pendingPrompt == null ? next : _choose(next, target);
}

GameState _end(GameState state) => _do(state, const EndMainPhaseAction());

int _powerOf(GameState state, String id) {
  final (owner, card) = state.findInPlay(id)!;
  return state.effectivePower(owner, card, _catalog);
}

List<String> _ids(List<CardInstance> cards) => [
  for (final card in cards) card.instanceId,
];

void main() {
  group('printed power', () {
    test('the highest one counts, and changes come on top', () {
      var next = _state(['SHAPER', 'SHRINKER'], theirs: ['GIANT']);
      next = _aim(next, 'shrinker', 'giant');
      expect(_powerOf(next, 'giant'), 0);
      next = _aim(next, 'shaper', 'giant');
      expect(_powerOf(next, 'giant'), 7000);
      next = next.copyWith(
        powerModifiers: [
          ...next.powerModifiers,
          const StatModifier(
            targetInstanceId: 'giant',
            delta: 1000,
            duration: .thisTurn,
            sourceSeat: .p1,
          ),
        ],
      );
      expect(_powerOf(next, 'giant'), 8000);
      final seen = ProjectedGameState.fromJson(
        projectGameState(next, .p2).toJson(),
      );
      final (owner, card) = seen.findInPlay('giant')!;
      expect(seen.effectivePower(owner, card, _catalog), 8000);
      // It lasts through the next turn, and then the printed one is back.
      next = _end(next);
      expect(_powerOf(next, 'giant'), 7000);
      next = _end(next);
      expect(_powerOf(next, 'giant'), 9000);
    });

    test('filters see the new one', () {
      final state = _state(['SHRINKER', 'HUNTER'], theirs: ['GIANT']);
      expect(_use(state, 'hunter').p2.characters, hasLength(1));
      final shrunk = _aim(state, 'shrinker', 'giant');
      expect(_use(shrunk, 'hunter').p2.characters, isEmpty);
    });

    test('it can always be on', () {
      expect(_powerOf(_state(['TOTEM']), 'p1_leader'), 6000);
      expect(_powerOf(_state(['TOTEM']), 'p2_leader'), 5000);
    });
  });

  group('per', () {
    test('an ability that is always on keeps counting', () {
      expect(_powerOf(_state(['GHOUL'], trash: 1), 'ghoul'), 5000);
      expect(_powerOf(_state(['GHOUL'], trash: 5), 'ghoul'), 7000);
    });

    test('an effect counts once, when it happens', () {
      var next = _state(['CHORUS', 'PLAIN'], theirs: ['GIANT']);
      next = _aim(next, 'chorus', 'giant');
      expect(_powerOf(next, 'giant'), 7000);
      next = next.withBoard(.p1, next.p1.copyWith(characters: const []));
      expect(_powerOf(next, 'giant'), 7000);
    });
  });

  test('nothing to count is nothing that can be done', () {
    final none = _use(_state(['HOPEFUL']), 'hopeful');
    expect(none.pendingPrompt, isNull);
    expect(none.p1.hand, isEmpty);
    final one = _use(_state(['HOPEFUL'], trash: 1), 'hopeful');
    expect(one.pendingPrompt, isNotNull);
  });

  group('power as a cost', () {
    test('it is paid in full, and only while the card fits', () {
      final state = _state(['DEBTOR']);
      final done = _use(state, 'debtor');
      expect(_powerOf(done, 'p1_leader'), 0);
      expect(done.p1.hand, hasLength(1));
      final rested = state.withBoard(
        .p1,
        state.p1.copyWith(leader: state.p1.leader.copyWith(rested: true)),
      );
      expect(
        _engine
            .applyAction(
              rested,
              .p1,
              const ActivateAbilityAction(
                sourceInstanceId: 'debtor',
                abilityId: 'a',
              ),
            )
            .errorOrNull,
        isNotNull,
      );
    });

    test('the card that stays in play can pay for that', () {
      var next = _use(_state(['SMASHER'], theirs: ['ANCHOR']), 'smasher');
      next = _do(next, const ConfirmAbilityAction(use: true));
      expect(_ids(next.p2.characters), ['anchor']);
      expect(_powerOf(next, 'anchor'), 3000);
    });
  });

  group('Energy', () {
    GameState energy(GameState state, PlayerSeat seat, int active) =>
        state.withBoard(
          seat,
          state
              .boardOf(seat)
              .copyWith(activeEnergy: active, restedEnergy: 5 - active),
        );
    List<String> labels(GameState state) =>
        (state.pendingPrompt! as ChooseOptionPrompt).labels;
    (int, int) of(PlayerBoardState board) =>
        (board.activeEnergy, board.restedEnergy);
    GameState pick(GameState state, String label) =>
        _do(state, ChooseOptionAction(labels(state).indexOf(label)));

    test('it can pay like a card, in any mix', () {
      final state = _state(['STOKER']);
      var next = _use(state, 'stoker');
      expect(labels(next), [
        'Rest no Energy',
        'Rest 1 Energy',
        'Rest 2 Energy',
      ]);
      expect(of(pick(next, 'Rest 2 Energy').p1), (3, 2));
      expect(pick(next, 'Rest 2 Energy').p1.hand, hasLength(1));
      final cards = pick(next, 'Rest no Energy');
      expect(of(cards.p1), (5, 0));
      expect(cards.p1.leader.rested, isTrue);
      expect(cards.p1.characters.single.rested, isTrue);
      next = _choose(pick(next, 'Rest 1 Energy'), 'p1_leader');
      expect(of(next.p1), (4, 1));
      expect(next.p1.characters.single.rested, isFalse);
      expect(next.p1.hand, hasLength(1));
    });

    test('only what is there can pay', () {
      final state = _state(['STOKER']);
      final tired = state.withBoard(
        .p1,
        state.p1.copyWith(leader: state.p1.leader.copyWith(rested: true)),
      );
      expect(labels(_use(tired, 'stoker')), ['Rest 1 Energy', 'Rest 2 Energy']);
      expect(
        _engine
            .applyAction(
              energy(tired, .p1, 0),
              .p1,
              const ActivateAbilityAction(
                sourceInstanceId: 'stoker',
                abilityId: 'a',
              ),
            )
            .errorOrNull,
        isNotNull,
      );
      final cards = _use(energy(state, .p1, 0), 'stoker');
      expect(cards.pendingPrompt, isNull);
      expect(cards.p1.hand, hasLength(1));
    });

    test('an effect can rest it instead of cards that fit', () {
      final next = _use(
        _state(['FREEZER'], theirs: ['PLAIN', 'GIANT']),
        'freezer',
      );
      final one = pick(next, 'Rest 1 Energy');
      expect(of(one.p2), (4, 1));
      expect([for (final c in one.p2.characters) c.rested], [true, false]);
      final both = pick(next, 'Rest 2 Energy');
      expect(both.pendingPrompt, isNull);
      expect(of(both.p2), (3, 2));
    });

    test('an effect rests as much as there is', () {
      final state = _state(['DAMPER']);
      expect(of(_use(state, 'damper').p2), (3, 2));
      expect(of(_use(energy(state, .p2, 1), 'damper').p2), (0, 5));
    });

    test('its owner chooses what goes back, and reacts to that', () {
      final state = _state(['SIPHON'], theirs: ['KEEPER']);
      var next = _use(energy(state, .p2, 2), 'siphon');
      final prompt = next.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.player, PlayerSeat.p2);
      expect(prompt.candidateInstanceIds, ['energy_rested', 'energy_active']);
      next = _choose(next, 'energy_rested');
      expect(of(next.p2), (2, 2));
      expect(next.p2.energyDeck, 6);
      expect(next.p1.energyDeck, 5);
      expect(next.p2.hand, hasLength(1));
    });

    test('only active Energy can pay if a card says so', () {
      final state = _state(['BURNER']);
      final next = _use(energy(state, .p1, 3), 'burner');
      expect(next.pendingPrompt, isNull);
      expect(of(next.p1), (1, 2));
      expect(next.p1.energyDeck, 7);
      expect(
        _engine
            .legalActions(energy(state, .p1, 1), .p1)
            .whereType<ActivateAbilityAction>(),
        isEmpty,
      );
    });
  });

  group('at the end of the turn', () {
    test('it happens once, before the other turn', () {
      var next = _use(_state(['WAKER']), 'waker');
      expect(next.p1.characters.single.rested, isTrue);
      expect(next.p1.hand, isEmpty);
      next = _end(next);
      expect(next.activePlayer, PlayerSeat.p2);
      expect(next.p1.characters.single.rested, isFalse);
      expect(next.p1.hand, hasLength(1));
      expect(next.atEndOfTurn, isEmpty);
      expect(_end(next).p1.hand, hasLength(2), reason: 'the draw of a turn');
    });

    test('it happens without its card, but not to a new one', () {
      final used = _use(_state(['WAKER']), 'waker');
      final gone = _end(
        used.withBoard(.p1, used.p1.copyWith(characters: const [])),
      );
      expect(gone.p1.hand, hasLength(1));

      var next = _use(_state(['BOOMERANG']), 'boomerang');
      expect(_ids(next.p1.hand), ['boomerang']);
      next = _do(next, const PlayCardAction(handInstanceId: 'boomerang'));
      next = _end(next);
      expect(_ids(next.p1.characters), ['boomerang']);
    });

    test('a card that comes back while the turn ends is new, too', () {
      var next = _state(['REVIVER', 'BOOMERANG']);
      next = _use(_use(next, 'reviver'), 'boomerang');
      next = next.withBoard(
        .p1,
        next.p1.copyWith(hand: const [], trash: next.p1.hand),
      );
      next = _end(next);
      expect(next.pendingPrompt, isA<ConfirmAbilityPrompt>());
      next = _do(next, const ConfirmAbilityAction(use: true, index: 0));
      if (next.pendingPrompt != null) {
        next = _choose(next, 'boomerang');
      }
      expect(next.activePlayer, PlayerSeat.p2);
      expect(_ids(next.p1.characters), ['reviver', 'boomerang']);
    });

    test('a turn that ends with the phase of the player ends', () {
      final rules = jsonDecode(builtInRulesJson) as Map<String, Object?>;
      final turn = rules['turn']! as Map<String, Object?>;
      ((turn['phases']! as Map)['main'] as Map)['next'] = 'finish';
      (turn['phases']! as Map).remove('end');
      final engine = GameEngine(
        CardCatalog.fromManifest(_pack, rules: GameRules.fromJson(rules)),
      );
      final next = engine
          .applyAction(
            _use(_state(['WAKER']), 'waker'),
            .p1,
            const EndMainPhaseAction(),
          )
          .valueOrNull!;
      expect(next.activePlayer, PlayerSeat.p2);
      expect(next.turnEnding, isFalse);
      expect(next.p1.hand, hasLength(1));
      expect(engine.legalActions(next, .p2), isNotEmpty);
    });

    test('whoever listens gets the match after it, before the other turn', () {
      final ended = <GameState>[];
      final before = _use(_state(['WAKER']), 'waker');
      final next = GameEngine(
        _catalog,
        onTurnEnded: ended.add,
      ).applyAction(before, .p1, const EndMainPhaseAction()).valueOrNull!;
      final end = ended.single;
      expect(
        (end.activePlayer, end.turnNumber),
        (PlayerSeat.p1, before.turnNumber),
      );
      expect(end.p1.hand, hasLength(1));
      expect(end.p2.deck, hasLength(before.p2.deck.length));
      expect(next.p2.deck, hasLength(before.p2.deck.length - 1));
    });

    test('effects of this turn still count then', () {
      final next = _end(_use(_state(['STRONG']), 'strong'));
      expect(next.p1.hand, hasLength(1));
      expect(_powerOf(next, 'strong'), 5000);
    });
  });

  for (final (what, mine, theirs) in [
    (
      'power',
      ['SHAPER', 'CHORUS', 'DEBTOR', 'WAKER', 'STRONG'],
      ['GIANT', 'ANCHOR', 'GHOUL'],
    ),
    ('Energy', ['STOKER', 'FREEZER', 'DAMPER', 'BURNER'], ['SIPHON', 'KEEPER']),
  ]) {
    test('the solo opponent plays with abilities about $what', () {
      final bot = SoloBot(_catalog);
      var state = _state(mine, theirs: theirs);
      for (var i = 0; i < 60 && !state.isGameOver; i++) {
        final seat = PlayerSeat.values.firstWhere(
          (seat) => _engine.legalActions(state, seat).isNotEmpty,
        );
        state = _engine
            .applyAction(state, seat, bot.chooseAction(state, seat))
            .valueOrNull!;
      }
      expect(state.turnNumber, greaterThan(5));
    });
  }

  test('abilities keep these parts in JSON', () {
    for (final card in _catalog.search()) {
      final json = jsonDecode(jsonEncode(card.toJson())) as Map;
      expect(
        jsonEncode(CardDefinition.fromJson(json.cast<String, Object?>())),
        jsonEncode(card),
      );
    }
    const base = StatModifier(
      targetInstanceId: 'a',
      delta: 1,
      duration: .thisTurn,
      sourceSeat: .p1,
      isBase: true,
    );
    expect(StatModifier.fromJson(base.toJson()).isBase, isTrue);
  });

  test('parts that make no sense are refused', () {
    const thisTurn = {'duration': 'thisTurn'};
    Map<String, Object?> rest(String zone) => {
      'kind': 'restCards',
      'target': _at(zone, 'self', {'mustBeActive': true}),
      'count': 1,
      'orEnergy': true,
    };
    for (final costs in [
      [_power(_at('hand'), -1000, thisTurn)],
      [
        _power(_at('trash', 'self', {'excludeSelf': true}), -1000, thisTurn),
      ],
      [_power(_at('leader', 'opponent'), -1000, thisTurn)],
      [
        _power(_at('leader'), -1000, {'duration': 'continuous'}),
      ],
      [
        {
          'kind': 'koCards',
          'target': _at('character'),
          'count': 1,
          'orEnergy': true,
        },
      ],
      [rest('leader'), rest('character')],
      [
        rest('leader'),
        {'kind': 'returnEnergy', 'amount': 1},
      ],
    ]) {
      expect(
        () => CardDefinition.fromJson(
          _card('BAD', effects: _draw, ability: {'costs': costs}),
        ),
        throwsArgumentError,
        reason: '$costs',
      );
    }
    for (final effect in [
      {'kind': 'restEnergyCards', 'owner': 'any', 'count': 1},
      {'kind': 'returnEnergy', 'owner': 'any', 'amount': 1},
      {
        'kind': 'restTarget',
        'target': _at('character', 'any'),
        'orEnergy': true,
      },
      _basePower(_at('leader'), 1000, const {}),
      _power(_at('leader'), 1000, {...thisTurn, 'per': <String, Object?>{}}),
      _power(_at('leader'), 1000, {
        ...thisTurn,
        'per': {'of': 'hand', 'every': 0},
      }),
      _power(_at('leader'), 1000, {
        ...thisTurn,
        'per': {'filter': _at('hand')},
      }),
      _power(_at('leader'), 1000, {
        ...thisTurn,
        'per': {'filter': _at('trash'), 'of': 'hand'},
      }),
      {
        'kind': 'atEndOfTurn',
        'effects': [
          {'kind': 'atEndOfTurn', 'effects': _draw},
        ],
      },
      {
        'kind': 'atEndOfTurn',
        'effects': [
          {'kind': 'useAbility', 'trigger': 'onPlay'},
        ],
      },
    ]) {
      expect(
        () => CardDefinition.fromJson(_card('BAD', effects: [effect])),
        throwsArgumentError,
        reason: '$effect',
      );
    }
  });
}

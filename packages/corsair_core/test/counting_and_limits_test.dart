import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _draw = [
  {'kind': 'draw', 'count': 1},
];

Map<String, Object?> _at(
  String zone, [
  String owner = 'self',
  Map<String, Object?> more = const {},
]) => {'owner': owner, 'zone': zone, ...more};

final _self = _at('character', 'self', {'onlySelf': true});

/// A Character called [id] that does [effects] when its player likes, unless
/// told otherwise by [ability].
Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>>? effects,
  Map<String, Object?> ability = const {},
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 3,
  'power': 5000,
  if (effects != null)
    'abilities': [
      {
        'id': 'a',
        'trigger': 'activateMain',
        if (!ability.containsKey('trigger')) 'oncePerTurn': true,
        'effects': effects,
        ...ability,
      },
    ],
  ...more,
};

Map<String, Object?> _if(Map<String, Object?> condition) => {
  'conditions': [condition],
};

const _always = {'trigger': 'continuous'};

final _pack = CardPackManifest.parse(
  jsonEncode({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card(
        'EVENT',
        effects: _draw,
        ability: {'trigger': 'onPlay'},
        more: {'type': 'event', 'power': null},
      ),
      _card(
        'FIEND',
        more: {
          'traits': ['Fiend'],
        },
      ),
      _card(
        'COVEN',
        effects: _draw,
        ability: _if({
          'kind': 'onlyMatching',
          'filter': _at('character', 'self', {'requiredTrait': 'Fiend'}),
        }),
        more: {
          'traits': ['Fiend'],
        },
      ),
      _card(
        'EXILE',
        effects: _draw,
        ability: _if({
          'kind': 'onlyMatching',
          'filter': _at('trash', 'opponent', {'requiredTrait': 'Fiend'}),
        }),
      ),
      _card(
        'SLEEPER',
        effects: _draw,
        ability: _if({
          'kind': 'count',
          'of': 'restedCards',
          'owner': 'any',
          'min': 4,
        }),
      ),
      _card(
        'SEER',
        effects: _draw,
        ability: _if({'kind': 'count', 'of': 'faceUpLife', 'min': 2}),
      ),
      _card(
        'CLIMBER',
        effects: [
          {
            'kind': 'modifyPower',
            'target': _at('character', 'any', {'minAttachedEnergy': 2}),
            'delta': 1000,
            'duration': 'untilEndOfNextTurn',
            'minTargets': 1,
          },
        ],
      ),
      _card(
        'WARD',
        effects: [
          {
            'kind': 'grantKeyword',
            'target': _self,
            'keyword': 'koProof',
            'duration': 'untilEndOfNextTurn',
            'minTargets': 1,
          },
        ],
      ),
      _card(
        'EMBARGO',
        effects: [
          {
            'kind': 'forbidPlay',
            'filter': _at('hand', 'opponent'),
            'duration': 'untilEndOfNextTurn',
          },
        ],
      ),
      _card(
        'SMASHER',
        effects: [
          {'kind': 'koTarget', 'target': _at('character', 'any')},
        ],
      ),
      _card(
        'QUAKE',
        effects: [
          {'kind': 'koAll', 'target': _at('character', 'opponent')},
        ],
      ),
      _card(
        'GALE',
        effects: [
          {'kind': 'bounceToHand', 'target': _at('character', 'opponent')},
        ],
      ),
      _card(
        'MIMIC',
        effects: [
          {
            'kind': 'setBasePower',
            'target': _self,
            'sameAs': _at('leader', 'opponent'),
            'duration': 'thisTurn',
            'minTargets': 1,
          },
        ],
      ),
      _card(
        'SHADOW',
        effects: [
          {
            'kind': 'setBasePower',
            'target': _self,
            'sameAs': _at('character', 'opponent', {'mustBeRested': true}),
          },
        ],
        ability: _always,
      ),
      _card(
        'FURNACE',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'returnEnergy', 'amount': 2, 'orMore': true},
          ],
        },
      ),
      _card(
        'KEEPER',
        effects: _draw,
        ability: {'trigger': 'onEnergyReturned', 'min': 4},
      ),
      _card(
        'LULLABY',
        effects: [
          {
            'kind': 'restTarget',
            'target': _at('character', 'any'),
            'allTargets': true,
          },
        ],
      ),
      _card(
        'FANFARE',
        effects: [
          {'kind': 'setActive', 'target': _at('field'), 'allTargets': true},
        ],
      ),
      _card(
        'TITHE',
        effects: [
          {'kind': 'trashLifeDownTo', 'count': 1, 'owner': 'opponent'},
          {'kind': 'discardDownTo', 'count': 2, 'owner': 'opponent'},
        ],
      ),
      _card(
        'PENANCE',
        effects: [
          {'kind': 'trashLifeDownTo', 'count': 3},
          {'kind': 'discardDownTo', 'count': 1},
        ],
      ),
      _card(
        'STUDENT',
        effects: [
          {'kind': 'draw', 'upToHand': 3},
        ],
      ),
      _card(
        'WAITER',
        effects: [
          {
            'kind': 'mayDo',
            'effects': [
              {'kind': 'draw', 'upToHand': 3},
            ],
          },
        ],
      ),
      _card(
        'BROKER',
        effects: [
          {
            'kind': 'modifyCost',
            'target': _at('hand', 'self', {
              'cardTypes': ['character'],
            }),
            'delta': -1,
          },
        ],
        ability: _always,
      ),
    ],
  }),
);
final _catalog = CardCatalog.fromManifest(_pack);
final _engine = GameEngine(_catalog);

CardInstance _own(String id) =>
    CardInstance(instanceId: id.toLowerCase(), cardId: id, turnPlayed: 1);

/// [mine] are in play for the first player, whose turn it is. Those in [hand]
/// are in that player's hand, and both have [cards] more.
GameState _state(
  List<String> mine, {
  List<String> theirs = const [],
  List<String> hand = const [],
  int cards = 0,
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
    characters: [for (final id in seat == .p1 ? mine : theirs) _own(id)],
    hand: [
      if (seat == .p1)
        for (final id in hand)
          CardInstance(instanceId: 'h_${id.toLowerCase()}', cardId: id),
      for (var i = 0; i < cards; i++)
        CardInstance(instanceId: '${seat.name}_h$i', cardId: 'PLAIN'),
    ],
    activeEnergy: 3,
    restedEnergy: 2,
    energyDeck: 5,
    deck: [
      for (var i = 0; i < 20; i++)
        CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
    ],
    life: [
      for (var i = 0; i < 4; i++)
        CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
    ],
    trash: const [],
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

/// [state] in which the Characters called [ids] are changed by [change].
GameState _changed(
  GameState state,
  Set<String> ids,
  CardInstance Function(CardInstance card) change,
) => PlayerSeat.values.fold(state, (next, seat) {
  final board = next.boardOf(seat);
  return next.withBoard(
    seat,
    board.copyWith(
      characters: [
        for (final c in board.characters)
          if (ids.contains(c.instanceId)) change(c) else c,
      ],
    ),
  );
});

GameState _rested(GameState state, Set<String> ids) =>
    _changed(state, ids, (c) => c.copyWith(rested: true));

GameState _do(GameState state, GameAction action) {
  final seat = state.pendingPrompt?.player ?? state.activePlayer;
  final result = _engine.applyAction(state, seat, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _use(GameState state, String id) =>
    _do(state, ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'));

bool _canUse(GameState state, String id) => _engine
    .legalActions(state, state.activePlayer)
    .any((a) => a is ActivateAbilityAction && a.sourceInstanceId == id);

GameState _choose(GameState state, List<String> ids) =>
    _do(state, SelectTargetsAction(targetInstanceIds: ids));

GameState _end(GameState state) => _do(state, const EndMainPhaseAction());

int _powerOf(GameState state, String id) {
  final (owner, card) = state.findInPlay(id)!;
  return state.effectivePower(owner, card, _catalog);
}

bool _isRested(GameState state, String id) => state.findInPlay(id)!.$2.rested;

void main() {
  test('all cards of a place have to fit, and there has to be one', () {
    expect(_canUse(_state(['COVEN', 'FIEND']), 'coven'), isTrue);
    expect(_canUse(_state(['COVEN', 'PLAIN']), 'coven'), isFalse);
    final state = _state(['EXILE']);
    GameState trash(List<String> ids) => state.withBoard(
      .p2,
      state.p2.copyWith(trash: [for (final id in ids) _own(id)]),
    );
    expect(_canUse(state, 'exile'), isFalse);
    expect(_canUse(trash(['FIEND']), 'exile'), isTrue);
    expect(_canUse(trash(['FIEND', 'PLAIN']), 'exile'), isFalse);
  });

  test('rested cards count together with rested Energy', () {
    // Both players have two rested Energy.
    expect(_canUse(_state(['SLEEPER']), 'sleeper'), isTrue);
    final one = _state(['SLEEPER', 'PLAIN'], theirs: ['FIEND']);
    final less = one.withBoard(
      .p2,
      one.p2.copyWith(activeEnergy: 5, restedEnergy: 0),
    );
    expect(_canUse(less, 'sleeper'), isFalse);
    expect(_canUse(_rested(less, {'plain'}), 'sleeper'), isFalse);
    expect(_canUse(_rested(less, {'plain', 'fiend'}), 'sleeper'), isTrue);
  });

  test('Life that everyone can see counts', () {
    final state = _state(['SEER']);
    GameState up(int count) => state.withBoard(
      .p1,
      state.p1.copyWith(
        life: [
          for (final (i, card) in state.p1.life.indexed)
            card.copyWith(faceUp: i < count),
        ],
      ),
    );
    expect(_canUse(up(1), 'seer'), isFalse);
    expect(_canUse(up(2), 'seer'), isTrue);
  });

  group('until the end of the next turn', () {
    final state = _changed(_state(['CLIMBER', 'PLAIN'], theirs: ['FIEND']), {
      'plain',
    }, (c) => c.copyWith(attachedEnergy: 2));

    test('it begins with a card that has enough Energy', () {
      final next = _use(state, 'climber');
      // The only one that fits.
      expect(next.powerModifiers.single.targetInstanceId, 'plain');
      expect(_powerOf(next, 'plain'), 8000);
    });

    test('it lasts through the other turn and the own one after that', () {
      var next = _use(state, 'climber');
      for (final power in [6000, 6000, 5000]) {
        next = _end(next);
        expect(_powerOf(next, 'plain'), power, reason: '${next.turnNumber}');
      }
    });

    test('one from the turn of the opponent ends with the own turn', () {
      final now = state.copyWith(
        powerModifiers: const [
          StatModifier(
            targetInstanceId: 'fiend',
            delta: 1000,
            duration: .untilEndOfNextTurn,
            sourceSeat: .p2,
          ),
        ],
      );
      final theirs = _end(now);
      expect(_powerOf(theirs, 'fiend'), 6000);
      expect(_powerOf(_end(theirs), 'fiend'), 5000);
    });

    test('it also works for keywords and for what is forbidden', () {
      var next = _use(_use(_state(['WARD', 'EMBARGO']), 'ward'), 'embargo');
      for (final lasts in [true, true, false]) {
        next = _end(next);
        expect(next.keywordModifiers, hasLength(lasts ? 1 : 0));
        expect(next.restrictions, hasLength(lasts ? 1 : 0));
      }
    });
  });

  test('a K.O.-proof card falls by own effects, and can be removed', () {
    // The other player has the ward, and gets it before the turn.
    GameState turn(List<String> mine, List<String> theirs) =>
        _state(mine, theirs: theirs).copyWith(
          keywordModifiers: const [
            KeywordModifier(
              targetInstanceId: 'ward',
              keyword: .koProof,
              duration: .untilEndOfOpponentTurn,
              sourceSeat: .p2,
            ),
          ],
        );
    final smash = _use(turn(['SMASHER'], ['WARD', 'PLAIN']), 'smasher');
    expect(
      (smash.pendingPrompt! as SelectTargetsPrompt).candidateInstanceIds,
      isNot(contains('ward')),
    );
    final quake = _use(turn(['QUAKE'], ['WARD', 'PLAIN']), 'quake');
    expect(quake.p2.characters.single.instanceId, 'ward');
    final gale = _use(turn(['GALE'], ['WARD']), 'gale');
    expect(
      (gale.pendingPrompt == null ? gale : _choose(gale, ['ward']))
          .p2
          .characters,
      isEmpty,
    );
    final own = _use(turn(['SMASHER', 'WARD'], []), 'smasher');
    expect(_choose(own, ['ward']).p1.trash.single.instanceId, 'ward');
  });

  test('a card takes the power of another one as its printed power', () {
    final state = _state(['MIMIC']).copyWith(
      powerModifiers: const [
        StatModifier(
          targetInstanceId: 'p2_leader',
          delta: 3000,
          duration: .thisTurn,
          sourceSeat: .p2,
        ),
      ],
    );
    final next = _use(state, 'mimic');
    expect(_powerOf(next, 'mimic'), 8000);
    // It stays what it was at that moment.
    expect(
      _powerOf(
        next.copyWith(powerModifiers: [next.powerModifiers.last]),
        'mimic',
      ),
      8000,
    );
    expect(_powerOf(_end(next), 'mimic'), 5000);
  });

  test('that can always be on, with the strongest one, if there is any', () {
    final state = _state(['SHADOW'], theirs: ['FIEND', 'PLAIN']).copyWith(
      powerModifiers: const [
        StatModifier(
          targetInstanceId: 'fiend',
          delta: -2000,
          duration: .thisTurn,
          sourceSeat: .p2,
        ),
        StatModifier(
          targetInstanceId: 'plain',
          delta: 1000,
          duration: .thisTurn,
          sourceSeat: .p2,
        ),
      ],
    );
    expect(_powerOf(state, 'shadow'), 5000);
    expect(_powerOf(_rested(state, {'fiend'}), 'shadow'), 3000);
    expect(_powerOf(_rested(state, {'fiend', 'plain'}), 'shadow'), 6000);
  });

  group('Energy, or more', () {
    test('the player says how much goes back, and which', () {
      final state = _changed(_state(['FURNACE', 'KEEPER']), {
        'keeper',
      }, (c) => c.copyWith(attachedEnergy: 1));
      // Five in the area, and one that is attached.
      final more = state.withBoard(.p1, state.p1.copyWith(energyDeck: 4));
      final asked = _use(more, 'furnace');
      expect((asked.pendingPrompt! as ChooseOptionPrompt).labels, [
        for (var n = 2; n <= 6; n++) 'Return $n Energy',
      ]);

      // All of it, so which is no question.
      final all = _do(asked, const ChooseOptionAction(4));
      expect(all.pendingPrompt, isNull);
      expect(all.p1.energyDeck, 10);
      expect(all.p1.characters.last.attachedEnergy, 0);
      // The cost was one payment, for which another card waits.
      expect(all.p1.hand, hasLength(2));

      var two = _do(asked, const ChooseOptionAction(0));
      two = _choose(two, ['keeper']);
      two = _choose(two, [ReturnEnergyEffect.rested]);
      expect(two.pendingPrompt, isNull);
      expect(two.p1.energyDeck, 6);
      expect(two.p1.hand, hasLength(1));
    });

    test('just enough is no question, and less does not pay', () {
      GameState having(int rested) {
        final state = _state(['FURNACE']);
        return state.withBoard(
          .p1,
          state.p1.copyWith(
            activeEnergy: 0,
            restedEnergy: rested,
            energyDeck: 10 - rested,
          ),
        );
      }

      expect(_canUse(having(1), 'furnace'), isFalse);
      final next = _use(having(2), 'furnace');
      expect(next.pendingPrompt, isNull);
      expect(next.p1.energyDeck, 10);
      expect(next.p1.hand, hasLength(1));
    });

    test('the solo opponent returns as few as it can', () {
      final asked = _use(_state(['FURNACE']), 'furnace');
      expect(
        SoloBot(_catalog).chooseAction(asked, .p1),
        const ChooseOptionAction(0),
      );
    });
  });

  test('an effect can rest or wake all cards at once', () {
    final slept = _use(
      _state(['LULLABY', 'FANFARE', 'PLAIN'], theirs: ['FIEND']),
      'lullaby',
    );
    expect(slept.pendingPrompt, isNull);
    for (final id in ['lullaby', 'fanfare', 'plain', 'fiend']) {
      expect(_isRested(slept, id), isTrue, reason: id);
    }
    final awake = _use(slept, 'fanfare');
    expect(awake.pendingPrompt, isNull);
    expect(_isRested(awake, 'plain'), isFalse);
    expect(_isRested(awake, 'fiend'), isTrue);
  });

  group('down or up to a number', () {
    test('the opponent loses Life, and chooses what to trash', () {
      final next = _use(_state(['TITHE'], cards: 4), 'tithe');
      expect(next.p2.life, hasLength(1));
      expect(next.p2.trash, hasLength(3));
      final prompt = next.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.player, PlayerSeat.p2);
      expect((prompt.minTargets, prompt.maxTargets), (2, 2));
      final done = _choose(next, ['p2_h0', 'p2_h3']);
      expect(done.p2.hand, hasLength(2));
    });

    test('nothing happens to someone who has no more than that', () {
      final next = _use(_state(['PENANCE'], cards: 1), 'penance');
      expect(next.pendingPrompt, isNull);
      expect(next.p1.life, hasLength(3));
      expect(next.p1.hand, hasLength(1));
      final poor = _state(['PENANCE']);
      final again = _use(
        poor.withBoard(.p1, poor.p1.copyWith(life: const [])),
        'penance',
      );
      expect(again.p1.life, isEmpty);
    });

    test('cards are drawn up to a number', () {
      expect(
        _use(_state(['STUDENT'], cards: 1), 'student').p1.hand,
        hasLength(3),
      );
      expect(
        _use(_state(['STUDENT'], cards: 5), 'student').p1.hand,
        hasLength(5),
      );
      expect(
        _use(_state(['WAITER'], cards: 3), 'waiter').pendingPrompt,
        isNull,
      );
      expect(
        _use(_state(['WAITER'], cards: 2), 'waiter').pendingPrompt,
        isA<ChooseOptionPrompt>(),
      );
    });
  });

  test('a card in play makes some cards in hand cheaper', () {
    int costOf(GameState state, String id) => state.effectiveCost(
      state.p1.hand.firstWhere((c) => c.instanceId == id),
      _catalog,
    );
    final state = _state(['BROKER'], hand: ['PLAIN', 'EVENT']);
    expect(costOf(state, 'h_plain'), 2);
    expect(costOf(state, 'h_event'), 3);
    final played = _do(state, const PlayCardAction(handInstanceId: 'h_plain'));
    expect(played.p1.activeEnergy, 1);
    // It is not in play, so it changes nothing.
    expect(costOf(_state([], hand: ['PLAIN', 'BROKER']), 'h_plain'), 3);
  });

  for (final (mine, theirs) in [
    (
      ['COVEN', 'CLIMBER', 'MIMIC', 'FURNACE', 'TITHE'],
      ['WARD', 'PENANCE', 'SHADOW'],
    ),
    (
      ['SLEEPER', 'SEER', 'LULLABY', 'FANFARE', 'BROKER'],
      ['STUDENT', 'WAITER', 'QUAKE', 'EMBARGO'],
    ),
  ]) {
    for (final difficulty in BotDifficulty.values) {
      test('the ${difficulty.name} solo opponent plays with $mine', () {
        final bot = SoloBot(_catalog, difficulty: difficulty);
        var state = _state(mine, theirs: theirs, cards: 3);
        for (var i = 0; i < 60 && !state.isGameOver; i++) {
          final seat = PlayerSeat.values.firstWhere(
            (seat) => _engine.legalActions(state, seat).isNotEmpty,
          );
          state = _engine
              .applyAction(state, seat, bot.chooseAction(state, seat))
              .valueOrNull!;
        }
        expect(
          state.isGameOver || state.turnNumber > 5,
          isTrue,
          reason: '${state.pendingPrompt} ${state.log.lastOrNull?.message}',
        );
      });
    }
  }

  test('abilities keep these parts in JSON', () {
    for (final card in _catalog.search()) {
      final json = jsonDecode(jsonEncode(card.toJson())) as Map;
      expect(
        jsonEncode(CardDefinition.fromJson(json.cast<String, Object?>())),
        jsonEncode(card),
      );
    }
  });

  test('parts that make no sense are refused', () {
    const thisTurn = {'duration': 'thisTurn'};
    void refuses(
      List<Map<String, Object?>> effects, [
      Map<String, Object?> ability = const {},
    ]) => expect(
      () => CardDefinition.fromJson(
        _card('BAD', effects: effects, ability: ability),
      ),
      throwsArgumentError,
      reason: '$effects $ability',
    );
    refuses([
      {'kind': 'trashLifeDownTo', 'count': 1, 'owner': 'any'},
    ]);
    refuses([
      {'kind': 'discardDownTo', 'count': -1},
    ]);
    refuses([
      {'kind': 'draw', 'upToHand': 0},
    ]);
    refuses([
      {'kind': 'returnEnergy', 'amount': 1, 'orMore': true, 'activeOnly': true},
    ]);
    for (final filter in [
      {'minAttachedEnergy': 1},
      {
        'anyOf': [
          {'minAttachedEnergy': 1},
          {'maxCost': 1},
        ],
      },
    ]) {
      refuses([
        {'kind': 'playCard', 'target': _at('trash', 'self', filter)},
      ]);
    }
    final either = TargetFilter.fromJson(
      _at('hand', 'self', {'orZone': 'character', 'minAttachedEnergy': 1}),
    );
    expect(either.minAttachedEnergy, 1);
    refuses(
      [
        {'kind': 'draw', 'upToHand': 3, 'perTriggerCard': true},
      ],
      const {'trigger': 'onHandTrashed'},
    );
    refuses([
      {
        'kind': 'setBasePower',
        'target': _self,
        'sameAs': _at('trash'),
        ...thisTurn,
      },
    ]);
    refuses([
      {'kind': 'setBasePower', 'target': _self, ...thisTurn},
    ]);
    refuses([
      {
        'kind': 'restTarget',
        'target': _at('character', 'opponent'),
        'allTargets': true,
        'orEnergy': true,
      },
    ]);
    refuses(_draw, _if({'kind': 'onlyMatching', 'filter': _at('hand')}));
    refuses(_draw, const {
      'costs': [
        {
          'kind': 'returnEnergy',
          'amount': 1,
          'orMore': true,
          'activeOnly': true,
        },
      ],
    });
    refuses([
      {'kind': 'modifyCost', 'target': _at('hand', 'opponent'), 'delta': 1},
    ], _always);
  });
}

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

final _pack = CardPackManifest.parse(
  jsonEncode({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card('GIANT', more: {'power': 8000, 'cost': 7}),
      _card(
        'BLOCKER',
        more: {
          'keywords': ['blocker'],
        },
      ),
      _card('SMALL', more: {'cost': 2, 'power': 2000, 'counter': 1000}),
      _card('TINY', more: {'cost': 1, 'power': 1000}),
      _card('TWIN', more: {'name': 'SMALL', 'cost': 2, 'power': 2000}),
      for (final what in ['draw', 'lifeToHand', 'setEnergyActive'])
        _card(
          'NO_$what',
          effects: [
            {
              'kind': 'forbidEffect',
              'what': what,
              'duration': 'thisTurn',
              if (what == 'setEnergyActive') 'cardTypes': ['character'],
            },
          ],
        ),
      _card('DRAWER', effects: _draw),
      _card(
        'FILTERER',
        effects: [
          {'kind': 'drawThenTrash', 'drawCount': 2, 'trashCount': 1},
        ],
      ),
      _card(
        'NO_draw_type',
        effects: [
          {
            'kind': 'forbidEffect',
            'what': 'draw',
            'duration': 'thisTurn',
            'cardTypes': ['character'],
          },
        ],
      ),
      _card(
        'DIVER',
        effects: [
          {
            'kind': 'moveCards',
            'target': _at('character', 'self', {'onlySelf': true}),
            'to': 'deckBottom',
            'minTargets': 1,
          },
          ..._draw,
        ],
      ),
      _card(
        'SPELL',
        effects: _draw,
        ability: {'trigger': 'counter'},
        more: {'type': 'event', 'power': null, 'cost': 1},
      ),
      _card(
        'INSPIRER',
        effects: [
          {'kind': 'modifyCounter', 'target': _at('hand'), 'delta': 1000},
        ],
        ability: {'trigger': 'continuous'},
      ),
      _card(
        'TAKER',
        effects: [
          {'kind': 'setEnergyActive', 'count': 1},
        ],
        ability: {
          'costs': [
            {'kind': 'takeLife', 'count': 1},
          ],
        },
      ),
      _card(
        'LIFTER',
        effects: [
          {
            'kind': 'moveCards',
            'target': _at('life'),
            'to': 'hand',
            'minTargets': 1,
          },
          {'kind': 'setEnergyActive', 'count': 1},
        ],
      ),
      _card(
        'SHRINE',
        effects: [
          {'kind': 'setEnergyActive', 'count': 1},
        ],
        more: {'type': 'stage', 'power': null},
      ),
      _card(
        'SEER',
        effects: [
          {'kind': 'guessTopDeck', 'effects': _draw},
          {'kind': 'addEnergy', 'count': 1},
        ],
      ),
      _card(
        'SWEEPER',
        effects: [
          {
            'kind': 'koTarget',
            'target': _at('character', 'opponent', {'maxTotalPower': 4000}),
            'maxTargets': 3,
          },
        ],
      ),
      _card(
        'CALLER',
        effects: [
          {
            'kind': 'playCard',
            'target': _at('hand', 'self', {
              'cardTypes': ['character'],
              'differentNames': true,
              'maxTotalCost': 5,
            }),
            'maxTargets': 3,
          },
        ],
      ),
      _card(
        'CHOIR',
        effects: [
          {
            'kind': 'modifyPower',
            'target': _at('character', 'self', {'onlySelf': true}),
            'delta': 1000,
            'per': {
              'filter': _at('character', 'self', {'differentNames': true}),
            },
          },
          {
            'kind': 'modifyCounter',
            'target': _at('hand', 'self', {'minPower': 8000}),
            'value': 2000,
          },
        ],
        ability: {'trigger': 'continuous'},
      ),
      _card(
        'CROWD',
        effects: _draw,
        ability: {
          'conditions': [
            {
              'kind': 'matching',
              'filter': _at('character', 'self', {'differentNames': true}),
              'min': 3,
            },
          ],
        },
      ),
      _card(
        'TACTICIAN',
        effects: [
          {
            'kind': 'modifyCounter',
            'target': _at('hand', 'self', {
              'cardTypes': ['character'],
              'withoutCounter': true,
            }),
            'delta': 1000,
          },
          {
            'kind': 'modifyCounter',
            'target': _at('hand', 'self', {
              'cardTypes': ['stage'],
            }),
            'delta': 3000,
          },
        ],
        ability: {'trigger': 'continuous'},
      ),
      _card(
        'RESERVE',
        effects: [
          {
            'kind': 'modifyCounter',
            'target': _at('hand', 'self', {'onlySelf': true}),
            'delta': 2000,
          },
        ],
        ability: {
          'trigger': 'continuous',
          'conditions': [
            {
              'kind': 'matching',
              'filter': _at('character', 'self', {'withoutCounter': true}),
              'min': 1,
            },
          ],
        },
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

GameState _do(GameState state, GameAction action) {
  final seat =
      state.pendingPrompt?.player ??
      state.battle?.defenderSeat ??
      state.activePlayer;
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

List<String> _ids(List<CardInstance> cards) => [
  for (final card in cards) card.instanceId,
];

SelectTargetsPrompt _asked(GameState state) =>
    state.pendingPrompt! as SelectTargetsPrompt;

GameState _option(GameState state, String label) => _do(
  state,
  ChooseOptionAction(
    (state.pendingPrompt! as ChooseOptionPrompt).labels.indexOf(label),
  ),
);

/// [state] with [cards] on top of the deck of [seat].
GameState _onTop(GameState state, PlayerSeat seat, List<String> cards) {
  final board = state.boardOf(seat);
  return state.withBoard(
    seat,
    board.copyWith(
      deck: [
        for (final id in cards) CardInstance(instanceId: 'top_$id', cardId: id),
        ...board.deck,
      ],
    ),
  );
}

void main() {
  group('a player gives up', () {
    test('to draw by effects', () {
      var state = _state(['NO_draw', 'DRAWER', 'SEER']);
      state = _use(_use(state, 'no_draw'), 'drawer');
      expect(state.p1.hand, isEmpty);
      // The Draw Phase and the opponent go on, and it ends with the turn.
      state = _do(state, const EndMainPhaseAction());
      expect(state.p2.hand, hasLength(1));
      expect(state.restrictions, isEmpty);
    });

    test('to draw in any way', () {
      var state = _state(['NO_draw', 'FILTERER'], cards: 2);
      state = _use(_use(state, 'no_draw'), 'filterer');
      expect(state.p1.hand, hasLength(2));
      expect(_choose(state, ['p1_h0']).p1.hand, hasLength(1));
      // The card with the effect can be gone by then.
      final gone = _use(
        _use(_state(['NO_draw_type', 'DIVER']), 'no_draw_type'),
        'diver',
      );
      expect(gone.p1.hand, isEmpty);
    });

    test('to take Life by effects, also to pay', () {
      final state = _state(['NO_lifeToHand', 'TAKER', 'LIFTER']);
      expect(_canUse(state, 'taker'), isTrue);
      final next = _use(state, 'no_lifetohand');
      expect(_canUse(next, 'taker'), isFalse);
      final lifted = _use(next, 'lifter');
      expect(lifted.p1.life, hasLength(4));
      expect(lifted.p1.activeEnergy, state.p1.activeEnergy + 1);
      expect(_use(state, 'lifter').p1.life, hasLength(3));
    });

    test('to turn Energy active by effects of one type of card', () {
      final board = _state(['NO_setEnergyActive', 'LIFTER']);
      final state = board.withBoard(
        .p1,
        board.p1.copyWith(
          stage: CardInstance(instanceId: 'shrine', cardId: 'SHRINE'),
        ),
      );
      final next = _use(state, 'no_setenergyactive');
      expect(_use(next, 'lifter').p1.activeEnergy, state.p1.activeEnergy);
      expect(_use(next, 'shrine').p1.activeEnergy, state.p1.activeEnergy + 1);
      final forbidden = next.restrictions.single;
      expect(
        jsonEncode(Restriction.fromJson(forbidden.toJson())),
        jsonEncode(forbidden),
      );
    });
  });

  test('a player names a cost for the top card of a deck', () {
    final state = _onTop(_state(['SEER']), .p2, ['GIANT']);
    final asked = _use(state, 'seer');
    expect((asked.pendingPrompt! as ChooseOptionPrompt).labels, [
      'Cost 1',
      'Cost 2',
      'Cost 3',
      'Cost 7',
    ]);
    final right = _option(asked, 'Cost 7');
    expect(right.p1.hand, hasLength(1));
    expect(right.log.any((e) => e.message.contains('GIANT')), isTrue);
    final wrong = _option(asked, 'Cost 3');
    expect(wrong.p1.hand, isEmpty);
    for (final next in [right, wrong]) {
      expect(next.p2.deck.first.instanceId, 'top_GIANT');
      expect(next.p1.totalEnergy, state.p1.totalEnergy);
      expect(next.p1.energyDeck, state.p1.energyDeck - 1);
    }
  });

  group('cards that one choice takes together', () {
    test('stay below a total', () {
      final state = _state(
        ['SWEEPER'],
        theirs: ['SMALL', 'TINY', 'PLAIN', 'TWIN'],
      );
      final asked = _use(state, 'sweeper');
      expect(_asked(asked).candidateInstanceIds, ['small', 'tiny', 'twin']);
      final tooMany = _engine.applyAction(
        asked,
        .p1,
        SelectTargetsAction(targetInstanceIds: const ['small', 'tiny', 'twin']),
      );
      expect(tooMany.errorOrNull?.code, RuleErrorCode.invalidTarget);
      final next = _choose(asked, ['small', 'twin']);
      expect(_ids(next.p2.characters), ['tiny', 'plain']);
    });

    test('have different names', () {
      final state = _state(
        ['CALLER'],
        hand: ['SMALL', 'TWIN', 'TINY', 'PLAIN', 'GIANT'],
      );
      final asked = _use(state, 'caller');
      expect(_asked(asked).candidateInstanceIds, isNot(contains('h_giant')));
      for (final ids in [
        ['h_small', 'h_twin'],
        ['h_small', 'h_tiny', 'h_plain'],
      ]) {
        expect(
          _engine
              .applyAction(
                asked,
                .p1,
                SelectTargetsAction(targetInstanceIds: ids),
              )
              .errorOrNull,
          isNotNull,
        );
      }
      final next = _choose(asked, ['h_twin', 'h_tiny']);
      expect(_ids(next.p1.characters), ['caller', 'h_twin', 'h_tiny']);
    });

    test('do not limit who makes room for them', () {
      final state = _state(
        ['CALLER', 'GIANT', 'PLAIN', 'SMALL', 'TINY'],
        hand: ['TWIN', 'TINY'],
      );
      final full = _choose(_use(state, 'caller'), ['h_twin']);
      final next = _choose(full, ['giant']);
      expect(_ids(next.p1.trash), ['giant']);
      expect(_ids(next.p1.characters), contains('h_twin'));
    });

    test('count once for each name in a condition', () {
      expect(_canUse(_state(['CROWD', 'SMALL', 'TWIN']), 'crowd'), isFalse);
      expect(_canUse(_state(['CROWD', 'SMALL', 'TINY']), 'crowd'), isTrue);
    });
  });

  test('names count once for always-on power, too', () {
    final state = _state(['CHOIR', 'SMALL', 'TWIN', 'TINY'], hand: ['GIANT']);
    expect(
      state.effectivePower(.p1, state.p1.characters.first, _catalog),
      5000 + 3000,
    );
    expect(state.counterOf(state.p1.hand.single, _catalog), 2000);
  });

  test('cards in hand can have more of a Counter', () {
    int counter(GameState state, String id) => state.counterOf(
      state.p2.hand.firstWhere((c) => c.instanceId == id),
      _catalog,
    );
    GameState attacked(List<String> theirs) {
      final state = _state(['GIANT'], theirs: theirs);
      return _do(
        state.withBoard(
          .p2,
          state.p2.copyWith(
            hand: [
              for (final id in ['SMALL', 'TINY', 'SHRINE', 'RESERVE'])
                CardInstance(instanceId: 'h_$id', cardId: id),
            ],
          ),
        ),
        const DeclareAttackAction(
          attackerInstanceId: 'giant',
          targetInstanceId: 'p2_leader',
        ),
      );
    }

    final plain = attacked([]);
    expect(
      [for (final c in plain.p2.hand) counter(plain, c.instanceId)],
      [1000, 0, 0, 0],
    );
    expect(_engine.legalActions(plain, .p2), hasLength(2));

    final more = attacked(['TACTICIAN']);
    expect(
      [for (final c in more.p2.hand) counter(more, c.instanceId)],
      [1000, 1000, 3000, 3000],
    );
    // They only see backs.
    expect(
      jsonEncode(projectGameState(more, .p1).toJson()),
      isNot(contains('h_SHRINE')),
    );
    final next = _do(
      more,
      const PlayCounterCardAction(handInstanceId: 'h_SHRINE'),
    );
    expect(next.battle!.counterPowerBonus, 3000);
    expect(_ids(next.p2.trash), ['h_SHRINE']);
  });

  test('an Event with an ability to counter stays one', () {
    final state = _state(['GIANT'], theirs: ['INSPIRER']);
    final attacked = _do(
      state.withBoard(
        .p2,
        state.p2.copyWith(
          activeEnergy: 3,
          restedEnergy: 2,
          hand: [
            CardInstance(instanceId: 'spell', cardId: 'SPELL'),
            CardInstance(instanceId: 'tiny', cardId: 'TINY'),
          ],
        ),
      ),
      const DeclareAttackAction(
        attackerInstanceId: 'giant',
        targetInstanceId: 'p2_leader',
      ),
    );
    final next = _do(
      attacked,
      const PlayCounterCardAction(handInstanceId: 'spell'),
    );
    expect(next.battle!.counterPowerBonus, 0);
    expect((next.p2.activeEnergy, next.p2.hand.length), (2, 2));
  });

  for (final difficulty in BotDifficulty.values) {
    test('the ${difficulty.name} solo opponent plays with them', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      var state = _state(
        ['SEER', 'CALLER', 'SWEEPER', 'NO_draw'],
        theirs: ['TACTICIAN', 'SMALL', 'TINY', 'LIFTER'],
        hand: ['SMALL', 'TINY', 'SHRINE'],
        cards: 3,
      );
      for (var i = 0; i < 100 && !state.isGameOver; i++) {
        final seat = PlayerSeat.values.firstWhere(
          (seat) => _engine.legalActions(state, seat).isNotEmpty,
        );
        state = _do(state, bot.chooseAction(state, seat));
      }
      expect(state.isGameOver || state.turnNumber > 5, isTrue);
    });
  }

  for (final difficulty in const [
    BotDifficulty.standard,
    BotDifficulty.tactical,
  ]) {
    test('the ${difficulty.name} solo opponent chooses well', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      final state = _state(['SEER'], theirs: ['GIANT', 'GIANT', 'TINY']);
      final guessing = _use(state, 'seer');
      expect(
        (bot.chooseAction(guessing, .p1) as ChooseOptionAction).index,
        (guessing.pendingPrompt! as ChooseOptionPrompt).labels.indexOf(
          'Cost 7',
        ),
      );
      final sweeping = _use(
        _state(['SWEEPER'], theirs: ['SMALL', 'TINY', 'TWIN']),
        'sweeper',
      );
      expect(
        (bot.chooseAction(
          sweeping,
          .p1,
        ) as SelectTargetsAction).targetInstanceIds,
        hasLength(2),
      );
      final calling = _use(
        _state(['CALLER'], hand: ['SMALL', 'TWIN', 'TINY', 'PLAIN']),
        'caller',
      );
      expect(
        (bot.chooseAction(
          calling,
          .p1,
        ) as SelectTargetsAction).targetInstanceIds,
        hasLength(2),
      );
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
  });

  test('parts that make no sense are refused', () {
    void refuses(
      List<Map<String, Object?>> effects, {
      Map<String, Object?> ability = const {},
    }) => expect(
      () => CardDefinition.fromJson(
        _card('BAD', effects: effects, ability: ability),
      ),
      throwsArgumentError,
      reason: '$effects $ability',
    );
    refuses([
      {'kind': 'forbidEffect', 'what': 'play', 'duration': 'thisTurn'},
    ]);
    refuses([
      {'kind': 'guessTopDeck', 'effects': _draw, 'cost': 3},
    ]);
    refuses([
      {'kind': 'guessTopDeck', 'effects': <Object>[]},
    ]);
    final apart = _at('character', 'opponent', {'differentNames': true});
    refuses([
      {'kind': 'koTarget', 'target': apart, 'minTargets': 2, 'maxTargets': 2},
    ]);
    refuses([
      {'kind': 'moveCards', 'to': 'hand', 'target': apart, 'allTargets': true},
    ]);
    refuses(
      _draw,
      ability: {
        'costs': [
          {
            'kind': 'trashFromHand',
            'count': 1,
            'filter': _at('hand', 'self', {'maxTotalCost': 3}),
          },
        ],
      },
    );
    refuses(
      _draw,
      ability: {
        'conditions': [
          {
            'kind': 'matching',
            'filter': _at('character', 'self', {'maxTotalPower': 3000}),
          },
        ],
      },
    );
    refuses([
      {
        'kind': 'searchTopDeck',
        'lookCount': 3,
        'filter': _at('deckTop', 'self', {'differentNames': true}),
      },
    ]);
    refuses([
      {'kind': 'modifyCounter', 'target': _at('hand'), 'delta': 1000},
    ]);
    refuses(
      [
        {'kind': 'modifyCounter', 'target': _at('character'), 'delta': 1000},
      ],
      ability: {'trigger': 'continuous'},
    );
  });
}

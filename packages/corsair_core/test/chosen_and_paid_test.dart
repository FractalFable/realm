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

Map<String, Object?> _chosen([
  String owner = 'self',
  String zone = 'character',
  Map<String, Object?> more = const {},
]) => _at(zone, owner, {'chosen': true, ...more});

/// Gives this card a thousand power for each card or Energy that was paid.
Map<String, Object?> _perPaid({int every = 1}) => {
  'kind': 'modifyPower',
  'target': _at('character', 'self', {'onlySelf': true}),
  'delta': 1000,
  'duration': 'thisTurn',
  'per': {'of': 'paid', if (every > 1) 'every': every},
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
      _card(
        'TRAINER',
        effects: [
          {
            'kind': 'withTarget',
            'target': _at('leaderOrCharacter'),
            'effects': [
              {
                'kind': 'modifyPower',
                'target': _chosen('self', 'leaderOrCharacter'),
                'delta': 2000,
                'duration': 'thisTurn',
              },
              {
                'kind': 'conditional',
                'conditions': [
                  {
                    'kind': 'matching',
                    'filter': _chosen('self', 'leaderOrCharacter', {
                      'cardTypes': ['character'],
                    }),
                  },
                ],
                'effects': [
                  {
                    'kind': 'grantKeyword',
                    'target': _chosen(),
                    'keyword': 'battleProof',
                    'duration': 'thisTurn',
                  },
                ],
              },
            ],
          },
          ..._draw,
        ],
      ),
      _card(
        'HEXER',
        effects: [
          {
            'kind': 'withTarget',
            'target': _at('character', 'opponent'),
            'effects': [
              {
                'kind': 'modifyPower',
                'target': _chosen('opponent'),
                'delta': -3000,
                'duration': 'thisTurn',
              },
              {
                'kind': 'conditional',
                'conditions': [
                  {
                    'kind': 'matching',
                    'filter': _chosen('opponent', 'character', {
                      'maxPower': 3000,
                    }),
                  },
                ],
                'effects': [
                  {'kind': 'koTarget', 'target': _chosen('opponent')},
                ],
              },
            ],
          },
        ],
      ),
      _card(
        'PAIR',
        effects: [
          {
            'kind': 'withTarget',
            'target': _at('character', 'opponent'),
            'maxTargets': 2,
            'effects': [
              {
                'kind': 'restTarget',
                'target': _chosen('opponent'),
                'maxTargets': 2,
              },
              {
                'kind': 'atEndOfTurn',
                'effects': [
                  {
                    'kind': 'moveCards',
                    'target': _chosen('opponent'),
                    'to': 'hand',
                    'maxTargets': 2,
                  },
                ],
              },
            ],
          },
        ],
      ),
      _card(
        'SUMMONER',
        effects: [
          {
            'kind': 'playCard',
            'target': _at('hand', 'self', {
              'cardTypes': ['character'],
            }),
            'then': [
              {
                'kind': 'grantKeyword',
                'target': _chosen(),
                'keyword': 'rush',
                'duration': 'thisTurn',
              },
            ],
          },
        ],
      ),
      for (final (id, every) in [('BURNER', 1), ('MISER', 2)])
        _card(
          id,
          effects: [_perPaid(every: every)],
          ability: {
            'costs': [
              {'kind': 'trashFromHand', 'count': 1, 'orMore': true},
            ],
          },
        ),
      _card(
        'RESTER',
        effects: [_perPaid()],
        ability: {
          'costs': [
            {'kind': 'restEnergy', 'amount': 1, 'orMore': true},
          ],
        },
      ),
      _card(
        'RECALLER',
        effects: [_perPaid()],
        ability: {
          'costs': [
            {
              'kind': 'moveCards',
              'target': _at('character', 'self', {'excludeSelf': true}),
              'to': 'hand',
              'count': 1,
              'orMore': true,
            },
          ],
        },
      ),
      _card(
        'SPENDER',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'returnEnergy', 'amount': 4},
            {'kind': 'restEnergy', 'amount': 3},
          ],
        },
      ),
      _card(
        'PHOENIX',
        effects: [
          {'kind': 'koAll', 'target': _at('character')},
          {
            'kind': 'revealTopDeck',
            'filter': _at('deckTop'),
            'effects': [
              {'kind': 'playFromTrash', 'maxCost': 1},
            ],
          },
        ],
        ability: {'trigger': 'onPlay'},
        more: {'cost': 0},
      ),
      _card(
        'SCHOLAR',
        effects: [
          {
            'kind': 'modifyCost',
            'target': _at('character', 'self', {'onlySelf': true}),
            'delta': 2,
            'per': {'of': 'trash', 'every': 2},
          },
        ],
        ability: {'trigger': 'continuous'},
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

int _powerOf(GameState state, String id) {
  final (owner, card) = state.findInPlay(id)!;
  return state.effectivePower(owner, card, _catalog);
}

bool _has(GameState state, String id, CardKeyword keyword) =>
    state.hasKeyword(state.findInPlay(id)!.$2, keyword, _catalog);

List<String> _candidates(GameState state) =>
    (state.pendingPrompt! as SelectTargetsPrompt).candidateInstanceIds;

void main() {
  group('one choice for several effects', () {
    test('all are about the same card', () {
      final asked = _use(_state(['TRAINER', 'PLAIN']), 'trainer');
      expect(_candidates(asked), ['p1_leader', 'trainer', 'plain']);
      final next = _choose(asked, ['plain']);
      expect(next.pendingPrompt, isNull);
      expect(_powerOf(next, 'plain') - _powerOf(asked, 'plain'), 2000);
      expect(_has(next, 'plain', .battleProof), isTrue);
      expect(_has(next, 'trainer', .battleProof), isFalse);
      expect(next.p1.hand, hasLength(1));
      final leader = _choose(asked, ['p1_leader']);
      expect(_has(leader, 'p1_leader', .battleProof), isFalse);
      expect(
        _powerOf(leader, 'p1_leader') - _powerOf(asked, 'p1_leader'),
        2000,
      );
      // Without a card, only what comes after it happens.
      final none = _choose(asked, []);
      expect(none.powerModifiers, isEmpty);
      expect(none.p1.hand, hasLength(1));
    });

    test('a later one sees what an earlier one did', () {
      final state = _state(['HEXER'], theirs: ['PLAIN', 'GIANT']);
      final weak = _choose(_use(state, 'hexer'), ['plain']);
      expect(weak.p2.trash.single.instanceId, 'plain');
      final strong = _choose(_use(state, 'hexer'), ['giant']);
      expect(strong.p2.trash, isEmpty);
      expect(_powerOf(strong, 'giant'), 5000);
    });

    test('also with two cards, and at the end of the turn', () {
      final state = _state(['PAIR'], theirs: ['PLAIN', 'GIANT', 'BLOCKER']);
      final next = _choose(_use(state, 'pair'), ['plain', 'giant']);
      expect(next.pendingPrompt, isNull);
      expect(
        [for (final c in next.p2.characters) c.rested],
        [true, true, false],
      );
      final end = _do(next, const EndMainPhaseAction());
      expect([for (final c in end.p2.characters) c.instanceId], ['blocker']);
      expect([
        for (final c in end.p2.hand) c.instanceId,
      ], containsAll(['plain', 'giant']));
    });

    test('a card that was played again is not the chosen one', () {
      final chosen = _choose(
        _use(_state(['PAIR', 'SUMMONER'], theirs: ['PLAIN']), 'pair'),
        ['plain'],
      );
      expect(chosen.atEndOfTurn, hasLength(1));
      List<String> left(GameState state) => [
        for (final c in _do(state, const EndMainPhaseAction()).p2.characters)
          c.instanceId,
      ];
      expect(left(chosen), isEmpty);
      final again = chosen.copyWith(
        atEndOfTurn: [
          for (final t in chosen.atEndOfTurn) t.withoutCard('plain'),
        ],
      );
      expect(left(again), ['plain']);
    });

    test('a card that an effect plays can get more', () {
      final state = _state(['SUMMONER'], hand: ['GIANT', 'PLAIN']);
      final next = _choose(_use(state, 'summoner'), ['h_giant']);
      expect(_has(next, 'h_giant', .rush), isTrue);
      expect(_has(next, 'summoner', .rush), isFalse);
      // Also when another one has to make room first.
      final full = _state(
        ['SUMMONER', 'PLAIN', 'GIANT', 'BLOCKER', 'TRAINER'],
        hand: ['HEXER', 'PLAIN'],
      );
      var made = _choose(_use(full, 'summoner'), ['h_hexer']);
      made = _choose(made, ['plain']);
      expect(made.pendingPrompt, isNull);
      expect(_has(made, 'h_hexer', .rush), isTrue);
    });
  });

  group('a cost of any size', () {
    test('counts the cards that were trashed', () {
      final state = _state(['BURNER', 'MISER'], cards: 3);
      final asked = _use(state, 'burner');
      final prompt = asked.pendingPrompt! as SelectTargetsPrompt;
      expect((prompt.minTargets, prompt.maxTargets), (1, 3));
      expect(
        projectGameState(asked, .p2).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      final two = _choose(asked, ['p1_h0', 'p1_h2']);
      expect(two.p1.trash, hasLength(2));
      expect(_powerOf(two, 'burner') - _powerOf(state, 'burner'), 2000);
      final all = _choose(_use(state, 'miser'), ['p1_h0', 'p1_h1', 'p1_h2']);
      expect(all.p1.hand, isEmpty);
      expect(_powerOf(all, 'miser') - _powerOf(state, 'miser'), 1000);
      expect(_canUse(_state(['BURNER']), 'burner'), isFalse);
      // The only card there is nobody has to choose.
      final one = _use(_state(['BURNER'], cards: 1), 'burner');
      expect(one.pendingPrompt, isNull);
      expect(_powerOf(one, 'burner') - _powerOf(state, 'burner'), 1000);
    });

    test('counts rested Energy', () {
      final state = _state(['RESTER']);
      final asked = _use(state, 'rester');
      expect((asked.pendingPrompt! as ChooseOptionPrompt).labels, [
        'Rest 1 Energy',
        'Rest 2 Energy',
        'Rest 3 Energy',
      ]);
      final next = _do(asked, const ChooseOptionAction(1));
      expect((next.p1.activeEnergy, next.p1.restedEnergy), (1, 4));
      expect(_powerOf(next, 'rester') - _powerOf(state, 'rester'), 2000);
    });

    test('counts Characters that go back to the hand', () {
      final state = _state(['RECALLER', 'PLAIN', 'GIANT']);
      final next = _choose(_use(state, 'recaller'), ['plain', 'giant']);
      expect(next.p1.hand, hasLength(2));
      expect(_powerOf(next, 'recaller') - _powerOf(state, 'recaller'), 2000);
    });
  });

  test('a cost can grow with a number, too', () {
    int cost(int trash) {
      final state = _state(['SCHOLAR']);
      final full = state.withBoard(
        .p1,
        state.p1.copyWith(
          trash: [
            for (var i = 0; i < trash; i++)
              CardInstance(instanceId: 't$i', cardId: 'PLAIN'),
          ],
        ),
      );
      return full.effectiveCost(full.p1.characters.single, _catalog);
    }

    expect(cost(5) - cost(1), 4);
  });

  for (final difficulty in BotDifficulty.values) {
    test('the ${difficulty.name} solo opponent plays with them', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      var state = _state(
        ['TRAINER', 'BURNER', 'RESTER', 'PAIR', 'SUMMONER'],
        theirs: ['HEXER', 'RECALLER', 'MISER', 'PLAIN'],
        hand: ['GIANT'],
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

  test('the solo opponent helps its own card, and hurts another', () {
    final bot = SoloBot(_catalog);
    final mine = _use(_state(['TRAINER'], theirs: ['PLAIN']), 'trainer');
    expect(
      (bot.chooseAction(
        mine,
        .p1,
      ) as SelectTargetsAction).targetInstanceIds.single,
      anyOf('trainer', 'p1_leader'),
    );
    final hex = _use(_state(['HEXER'], theirs: ['PLAIN', 'GIANT']), 'hexer');
    expect(
      (bot.chooseAction(hex, .p1) as SelectTargetsAction).targetInstanceIds,
      hasLength(1),
    );
  });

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
      List<Map<String, Object?>> effects, [
      List<Map<String, Object?>> costs = const [],
    ]) => expect(
      () => CardDefinition.fromJson(
        _card(
          'BAD',
          effects: effects,
          ability: {if (costs.isNotEmpty) 'costs': costs},
        ),
      ),
      throwsArgumentError,
      reason: '$effects $costs',
    );
    for (final per in [
      {'of': 'trash', 'every': 0},
      {'filter': _at('hand', 'opponent')},
    ]) {
      refuses([
        {
          'kind': 'modifyCost',
          'target': _at('character', 'opponent'),
          'delta': -1,
          'duration': 'thisTurn',
          'per': per,
        },
      ]);
    }
    refuses(_draw, [
      {'kind': 'trashFromHand', 'count': 0, 'orMore': true},
    ]);
    refuses([
      {
        'kind': 'payOrMore',
        'cost': {'kind': 'restSelf'},
        'maxTargets': 1,
      },
    ]);
    // Nothing was chosen or paid before.
    refuses([
      {'kind': 'koTarget', 'target': _chosen('opponent')},
    ]);
    refuses([_perPaid()]);
    refuses(
      [_perPaid()],
      [
        {'kind': 'returnEnergy', 'amount': 1, 'orMore': true},
      ],
    );
    final trash = {'kind': 'trashFromHand', 'count': 1, 'orMore': true};
    final rest = {'kind': 'restEnergy', 'amount': 1, 'orMore': true};
    refuses(_draw, [trash, rest]);
    refuses(_draw, [
      rest,
      {'kind': 'returnEnergy', 'amount': 1},
    ]);
    refuses(_draw, [
      {
        'kind': 'moveCards',
        'target': _at('deckTop'),
        'to': 'trash',
        'count': 1,
        'orMore': true,
      },
    ]);
    refuses([
      {
        'kind': 'withTarget',
        'target': _at('hand', 'opponent'),
        'effects': _draw,
      },
    ]);
    refuses([
      {'kind': 'withTarget', 'target': _at('character'), 'effects': <Object>[]},
    ]);
    refuses([
      {'kind': 'withTarget', 'target': _chosen(), 'effects': _draw},
    ]);
    refuses([
      {
        'kind': 'payOrMore',
        'cost': {...trash, 'kind': 'koCards', 'target': _at('character')},
        'maxTargets': 2,
      },
    ]);
  });

  test('Energy that one cost rests can pay another that returns it', () {
    final next = _use(_state(['SPENDER']), 'spender');
    expect(
      (next.p1.activeEnergy, next.p1.restedEnergy, next.p1.energyDeck),
      (0, 1, 9),
    );
  });

  test('a card that brings itself back forever stops at some point', () {
    var next = _do(
      _state([], hand: ['PHOENIX']),
      const PlayCardAction(handInstanceId: 'h_phoenix'),
    );
    for (var i = 0; next.pendingPrompt != null && i < 3; i++) {
      next = _choose(next, ['h_phoenix']);
    }
    expect(next.log.map((entry) => entry.type), contains('abilitiesStopped'));
    expect(next.pendingTriggers, isEmpty);
    expect(_engine.legalActions(next, .p1), isNotEmpty);
  });

  test('no card gives Energy to a Stage', () {
    CardDefinition giver(Map<String, Object?> target) =>
        CardDefinition.fromJson(
          _card(
            'GIVER',
            effects: [
              {'kind': 'attachRestedEnergy', 'target': target, 'count': 1},
            ],
          ),
        );
    expect(() => giver(_at('field')), throwsArgumentError);
    expect(() => giver(_at('trash')), throwsArgumentError);
    final characters = _at('field', 'self', {
      'cardTypes': ['character'],
    });
    expect(giver(characters).abilities, hasLength(1));
  });
}

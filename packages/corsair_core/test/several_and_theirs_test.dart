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
      for (final (id, more) in [
        ('GIVER', {'count': 1, 'maxTargets': 2}),
        ('RAIN', {'count': 1, 'allTargets': true}),
        ('CHARGER', {'count': 1, 'maxTargets': 2}),
        ('STORM', {'count': 2, 'allTargets': true}),
      ])
        _card(
          id,
          effects: [
            {
              'kind': 'attachRestedEnergy',
              'target': _at('leaderOrCharacter'),
              ...more,
            },
          ],
          ability: {if (id == 'CHARGER') 'trigger': 'whenAttacking'},
        ),
      _card(
        'KEEPER',
        effects: const [],
        ability: {
          'trigger': 'insteadOfLeaving',
          'by': 'opponentEffect',
          'optional': true,
          'costs': [
            {
              'kind': 'restCards',
              'target': _at('character', 'opponent', {'mustBeActive': true}),
              'count': 1,
            },
          ],
        },
      ),
      _card(
        'STRIKER',
        effects: [
          {'kind': 'koTarget', 'target': _at('character', 'opponent')},
        ],
      ),
      _card(
        'EXILER',
        effects: _draw,
        ability: {
          'costs': [
            {
              'kind': 'moveCards',
              'target': _at('character', 'opponent', {'maxCost': 3}),
              'to': 'lifeTopOrBottom',
              'faceUp': true,
              'count': 1,
            },
          ],
        },
      ),
      _card(
        'HEIR',
        effects: _draw,
        ability: {
          'costs': [
            {
              'kind': 'moveCards',
              'target': _at('character', 'self', {'excludeSelf': true}),
              'to': 'lifeTop',
              'faceUp': true,
              'count': 1,
            },
          ],
        },
      ),
      for (final (id, more) in [
        ('DIGGER', {'maxPicks': 2, 'to': 'trash'}),
        ('SEEKER', {'to': 'lifeTop'}),
        ('HERALD', {'to': 'lifeTop', 'faceUp': true}),
        ('ORACLE', {'to': 'lifeTop', 'maxPicks': 3}),
      ])
        _card(
          id,
          effects: [
            {
              'kind': 'searchTopDeck',
              'lookCount': 3,
              'filter': _at('deckTop'),
              ...more,
            },
          ],
        ),
      _card(
        'LOSER',
        effects: [
          {
            'kind': 'moveCards',
            'target': _at('hand'),
            'to': 'trash',
            'maxTargets': 1,
            'minTargets': 1,
            'chosenBy': 'opponent',
          },
        ],
      ),
      _card(
        'ANCHOR',
        more: {
          'keywords': ['restProof'],
        },
      ),
      _card(
        'TAPPER',
        effects: [
          {'kind': 'restTarget', 'target': _at('character', 'any')},
        ],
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

GameState _pick(GameState state, String? id) =>
    _do(state, SelectRevealedCardAction(chosenInstanceId: id));

void main() {
  group('rested Energy for several cards', () {
    Map<String, int> attached(GameState state) => {
      for (final c in [state.p1.leader, ...state.p1.characters])
        c.instanceId: c.attachedEnergy,
    };

    test('goes to those that the player chooses', () {
      final asked = _use(_state(['GIVER', 'PLAIN', 'GIANT']), 'giver');
      expect((_asked(asked).minTargets, _asked(asked).maxTargets), (0, 2));
      final next = _choose(asked, ['plain', 'p1_leader']);
      expect(attached(next), {
        'p1_leader': 1,
        'giver': 0,
        'plain': 1,
        'giant': 0,
      });
      expect(next.p1.restedEnergy, asked.p1.restedEnergy - 2);
    });

    test('goes to all of them, or to some if there is too little', () {
      GameState having(int rested, List<String> mine) {
        final state = _state(mine);
        return state.withBoard(.p1, state.p1.copyWith(restedEnergy: rested));
      }

      final all = _use(having(2, ['RAIN']), 'rain');
      expect(all.pendingPrompt, isNull);
      expect(attached(all), {'p1_leader': 1, 'rain': 1});

      final asked = _use(having(3, ['STORM', 'PLAIN']), 'storm');
      expect(_asked(asked).maxTargets, 2);
      final next = _choose(asked, ['plain', 'storm']);
      expect(attached(next), {'p1_leader': 0, 'storm': 1, 'plain': 2});
      expect(next.p1.restedEnergy, 0);
      expect(_use(having(0, ['STORM']), 'storm').pendingPrompt, isNull);
    });
  });

  group("the opponent's cards pay", () {
    test('by resting to keep a card in play', () {
      final state = _state(['STRIKER', 'PLAIN'], theirs: ['KEEPER']);
      var next = _use(state, 'striker');
      expect(next.pendingPrompt!.player, PlayerSeat.p2);
      next = _do(next, const ConfirmAbilityAction(use: true));
      expect(_asked(next).player, PlayerSeat.p2);
      expect(_asked(next).candidateInstanceIds, ['striker', 'plain']);
      next = _choose(next, ['plain']);
      expect(_ids(next.p2.characters), ['keeper']);
      expect(next.p1.characters.last.rested, isTrue);
    });

    test('by going to Life', () {
      final state = _state(['EXILER'], theirs: ['PLAIN', 'BLOCKER', 'GIANT']);
      var next = _use(state, 'exiler');
      expect(_asked(next).candidateInstanceIds, ['plain', 'blocker']);
      next = _choose(next, ['plain']);
      next = _do(next, const ChooseOptionAction(1));
      expect(next.p2.life.last.instanceId, 'plain');
      expect(next.p2.life.last.faceUp, isTrue);
      expect(next.p1.hand, hasLength(1));
      expect(_canUse(_state(['EXILER'], theirs: ['GIANT']), 'exiler'), isFalse);
    });
  });

  test('a card can go to Life face up to pay', () {
    final next = _choose(_use(_state(['HEIR', 'PLAIN', 'GIANT']), 'heir'), [
      'plain',
    ]);
    expect(next.p1.life.first.instanceId, 'plain');
    expect(next.p1.life.first.faceUp, isTrue);
  });

  group('a search', () {
    test('can take cards to the trash', () {
      final asked = _use(_state(['DIGGER']), 'digger');
      final top = _ids(
        (asked.pendingPrompt! as SelectFromRevealedPrompt).revealedCards,
      );
      final next = _pick(_pick(asked, top[0]), top[2]);
      expect(_ids(next.p1.trash), [top[0], top[2]]);
      expect(next.p1.deck.last.instanceId, top[1]);
      expect(next.p1.hand, isEmpty);
    });

    test('can take one to Life, which the opponent does not see', () {
      for (final (id, isSeen) in [('SEEKER', false), ('HERALD', true)]) {
        final asked = _use(_state([id]), id.toLowerCase());
        final top = _ids(
          (asked.pendingPrompt! as SelectFromRevealedPrompt).revealedCards,
        );
        final next = _pick(asked, top[1]);
        expect(next.p1.life, hasLength(asked.p1.life.length + 1));
        expect(next.p1.life.first.instanceId, top[1]);
        expect(next.p1.life.first.faceUp, isSeen);
        expect(next.log.last.message.contains('PLAIN'), isSeen);
        expect(
          jsonEncode(projectGameState(next, .p2).toJson()).contains(top[1]),
          isSeen,
        );
      }
    });
  });

  test('the first of several picks for Life is on top', () {
    final asked = _use(_state(['ORACLE']), 'oracle');
    final top = _ids(
      (asked.pendingPrompt! as SelectFromRevealedPrompt).revealedCards,
    );
    final next = _pick(_pick(_pick(asked, top[2]), top[0]), top[1]);
    expect(_ids(next.p1.life), [
      top[2],
      top[0],
      top[1],
      ..._ids(asked.p1.life),
    ]);
  });

  // The novice plays at random.
  for (final difficulty in const [
    BotDifficulty.standard,
    BotDifficulty.tactical,
  ]) {
    test('the ${difficulty.name} solo opponent uses all there is', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      final asked = _use(_state(['GIVER', 'PLAIN', 'GIANT']), 'giver');
      final given = bot.chooseAction(asked, .p1) as SelectTargetsAction;
      expect(given.targetInstanceIds, hasLength(2));

      final attacking = _do(
        _state(['CHARGER', 'GIANT']),
        const DeclareAttackAction(
          attackerInstanceId: 'charger',
          targetInstanceId: 'p2_leader',
        ),
      );
      final both = bot.chooseAction(attacking, .p1) as SelectTargetsAction;
      expect(both.targetInstanceIds, hasLength(2));
      expect(both.targetInstanceIds.first, 'charger');

      var digging = _use(_state(['DIGGER']), 'digger');
      final prompt = digging.pendingPrompt! as SelectFromRevealedPrompt;
      final cards = [...prompt.revealedCards];
      final better = CardInstance(
        instanceId: cards[0].instanceId,
        cardId: 'GIANT',
      );
      digging = digging.copyWith(
        pendingPrompt: SelectFromRevealedPrompt(
          player: .p1,
          sourceInstanceId: prompt.sourceInstanceId,
          revealedCards: [better, ...cards.skip(1)],
          eligibleInstanceIds: prompt.eligibleInstanceIds,
          picksLeft: 2,
          search: prompt.search,
        ),
      );
      expect(
        (bot.chooseAction(
          digging,
          .p1,
        ) as SelectRevealedCardAction).chosenInstanceId,
        cards[1].instanceId,
      );
    });
  }

  test('a hand that the opponent picks from loses a card by chance', () {
    final state = _state(['LOSER'], cards: 4);
    final next = _use(state, 'loser');
    expect(next.pendingPrompt, isNull);
    expect((next.p1.hand.length, next.p1.trash.length), (3, 1));
    expect(next.rngState, isNot(state.rngState));
  });

  test('restProof only stops the effects of the opponent', () {
    final state = _state(['TAPPER', 'ANCHOR'], theirs: ['ANCHOR', 'PLAIN']);
    // Both have the same id here, so there are only as many as can be rested.
    final asked = _use(
      _state(['TAPPER', 'PLAIN'], theirs: ['ANCHOR', 'GIANT']),
      'tapper',
    );
    expect(
      _asked(asked).candidateInstanceIds,
      unorderedEquals(['tapper', 'plain', 'giant']),
    );
    expect(
      _asked(_use(state, 'tapper')).candidateInstanceIds,
      containsAll(['anchor', 'plain']),
    );
  });

  for (final difficulty in BotDifficulty.values) {
    test('the ${difficulty.name} solo opponent plays with them', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      var state = _state(
        ['GIVER', 'EXILER', 'HEIR', 'DIGGER', 'STRIKER'],
        theirs: ['STORM', 'KEEPER', 'SEEKER', 'LOSER', 'TAPPER'],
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
    Map<String, Object?> search(Map<String, Object?> more) => {
      'kind': 'searchTopDeck',
      'lookCount': 3,
      'filter': _at('deckTop'),
      ...more,
    };
    refuses([
      search({'to': 'deckTop'}),
    ]);
    refuses([
      search({'to': 'trash', 'faceUp': true}),
    ]);
    refuses([
      {
        'kind': 'attachRestedEnergy',
        'target': _at('character', 'opponent'),
        'count': 1,
        'maxTargets': 2,
      },
    ]);
    refuses(_draw, [
      {
        'kind': 'moveCards',
        'target': _at('hand', 'opponent'),
        'to': 'trash',
        'count': 1,
      },
    ]);
    refuses(_draw, [
      {'kind': 'koCards', 'target': _at('character', 'opponent'), 'count': 1},
    ]);
    refuses(_draw, [
      {
        'kind': 'restCards',
        'target': _at('character', 'self', {'mustBeActive': true}),
        'count': 1,
        'faceUp': true,
      },
    ]);
    refuses(_draw, [
      {
        'kind': 'moveCards',
        'target': _at('character'),
        'to': 'hand',
        'faceUp': true,
        'count': 1,
      },
    ]);
  });
}

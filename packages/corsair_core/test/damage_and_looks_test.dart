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

final _self = _at('character', 'self', {'onlySelf': true});

Map<String, Object?> _more(Object target, {int delta = 1000}) => {
  'kind': 'modifyPower',
  'target': target,
  'delta': delta,
  'duration': 'thisTurn',
  'minTargets': 1,
};

Map<String, Object?> _swap(Object first, Object second) => {
  'kind': 'swapBasePower',
  'targets': [first, second],
  'duration': 'thisTurn',
};

final _pack = CardPackManifest.parse(
  jsonEncode({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card('GIANT', more: {'cost': 7, 'power': 9000}),
      _card('SMALL', more: {'cost': 2, 'power': 2000}),
      _card('SPARK', effects: _draw, ability: {'trigger': 'lifeTrigger'}),
      _card(
        'BURNER',
        effects: [
          {'kind': 'dealDamage', 'owner': 'opponent', 'count': 2},
          _more(_self),
        ],
      ),
      _card(
        'MARTYR',
        effects: [
          {
            'kind': 'mayDo',
            'effects': [
              {'kind': 'dealDamage', 'owner': 'self'},
            ],
            'ifDone': [_more(_self)],
          },
        ],
      ),
      _card(
        'RAIDER',
        effects: [
          {'kind': 'dealDamage', 'owner': 'opponent'},
        ],
        ability: {'trigger': 'whenAttacking'},
      ),
      _card(
        'MOURNER',
        effects: _draw,
        ability: {'trigger': 'onLifeLost', 'watch': _at('life', 'opponent')},
      ),
      _card(
        'WITNESS',
        effects: _draw,
        ability: {
          'trigger': 'onLifeLost',
          'watch': _at('life', 'opponent'),
          'by': 'ownEffect',
          'to': 'hand',
        },
      ),
      _card(
        'SPY',
        effects: [
          {
            'kind': 'revealHand',
            'owner': 'opponent',
            'filter': _at('hand', 'self', {'minCost': 7}),
            'effects': [_more(_self)],
          },
        ],
      ),
      _card(
        'PEEKER',
        effects: [
          {'kind': 'revealHand', 'owner': 'opponent', 'count': 1},
        ],
      ),
      _card(
        'SEER',
        effects: [
          {
            'kind': 'arrangeTopDeck',
            'owner': 'opponent',
            'count': 1,
            'to': 'deckTop',
          },
          _more(_self),
        ],
      ),
      _card(
        'TRADER',
        effects: [_swap(_at('character'), _at('character', 'opponent'))],
      ),
      _card('SMALLER', more: {'power': 1000}),
      _card(
        'STATUE',
        effects: [
          {'kind': 'setBasePower', 'power': 8000, 'target': _self},
        ],
        ability: {'trigger': 'continuous'},
      ),
      _card('CHEAP', more: {'cost': 1, 'power': 10000}),
      _card(
        'TAKER',
        effects: [_swap(_at('character', 'opponent'), _at('character'))],
      ),
      _card('MIXER', effects: [_swap(_at('character'), _at('character'))]),
      _card(
        'CALLER',
        effects: [
          {
            'kind': 'revealTopDeck',
            'filter': _at('deckTop', 'self', {'maxCost': 5}),
            'effects': [
              {
                'kind': 'mayDo',
                'effects': [
                  {
                    'kind': 'playCard',
                    'target': _at('deckTop', 'self', {'chosen': true}),
                    'minTargets': 1,
                  },
                ],
                'ifDone': [_more(_self)],
              },
            ],
            'to': 'deckBottom',
          },
        ],
      ),
      _card(
        'BAIT',
        effects: [
          {'kind': 'grantKeyword', 'keyword': 'drawsAttacks', 'target': _self},
        ],
        ability: {
          'trigger': 'continuous',
          'conditions': [
            {
              'kind': 'matching',
              'filter': _at('character', 'self', {
                'onlySelf': true,
                'mustBeRested': true,
              }),
            },
          ],
        },
      ),
      _card(
        'MIXUP',
        effects: [
          {
            'kind': 'moveCards',
            'target': _at('hand', 'opponent'),
            'to': 'deckShuffled',
            'allTargets': true,
          },
          {'kind': 'draw', 'count': 5, 'owner': 'opponent'},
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
  List<String> life = const [],
  List<String> trash = const [],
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
      if (seat == .p1)
        for (final id in life)
          CardInstance(instanceId: 'l_${id.toLowerCase()}', cardId: id),
      for (var i = 0; i < 4; i++)
        CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
    ],
    trash: [
      if (seat == .p1)
        for (final id in trash)
          CardInstance(instanceId: 't_${id.toLowerCase()}', cardId: id),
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

GameState _choose(GameState state, List<String> ids) =>
    _do(state, SelectTargetsAction(targetInstanceIds: ids));

List<String> _ids(List<CardInstance> cards) => [
  for (final card in cards) card.instanceId,
];

SelectTargetsPrompt _asked(GameState state) =>
    state.pendingPrompt! as SelectTargetsPrompt;

GameState _pick(GameState state, int option) =>
    _do(state, ChooseOptionAction(option));

/// The first player's [attacker] attacks [target] of the second player.
GameState _attack(GameState state, String attacker, String target) => _do(
  state,
  DeclareAttackAction(attackerInstanceId: attacker, targetInstanceId: target),
);

GameState _rested(GameState state, String id) => state.withBoard(
  .p2,
  state.p2.copyWith(
    characters: [
      for (final c in state.p2.characters)
        if (c.instanceId == id) c.copyWith(rested: true) else c,
    ],
  ),
);

int _power(GameState state, String id) => switch (state.findInPlay(id)!) {
  (final seat, final card) => state.effectivePower(seat, card, _catalog),
};

String? _problem(Map<String, Object?> card) {
  try {
    CardCatalog.fromManifest(
      CardPackManifest.parse(
        jsonEncode({
          'packId': 'p',
          'name': 'P',
          'version': '1',
          'cards': [card],
        }),
      ),
    );
    return null;
  } on Object catch (error) {
    return '$error';
  }
}

GameState _withDeckTop(GameState state, PlayerSeat seat, String cardId) {
  final board = state.boardOf(seat);
  return state.withBoard(
    seat,
    board.copyWith(
      deck: [
        CardInstance(instanceId: 'top', cardId: cardId),
        ...board.deck,
      ],
    ),
  );
}

GameState _withLife(GameState state, List<String> cards) => state.withBoard(
  .p2,
  state.p2.copyWith(
    life: [
      for (final (i, id) in cards.indexed)
        CardInstance(instanceId: 'x$i', cardId: id),
    ],
  ),
);

void main() {
  group('dealDamage', () {
    test('takes Life into the hand, and then more follows', () {
      final state = _use(_state(['BURNER', 'MOURNER']), 'burner');
      expect(state.p2.life, hasLength(2));
      expect(_ids(state.p2.hand), ['p2_l0', 'p2_l1']);
      expect(_power(state, 'burner'), 6000);
      // Someone who reacts to lost Life has done so for each.
      expect(state.p1.hand, hasLength(2));
    });

    test('lets the player use life triggers before it goes on', () {
      var state = _withLife(_state(['BURNER']), ['SPARK', 'SPARK', 'PLAIN']);
      state = _use(state, 'burner');
      expect(state.pendingPrompt, isA<LifeTriggerPrompt>());
      expect(state.pendingPrompt!.player, PlayerSeat.p2);
      expect(_power(state, 'burner'), 5000);
      state = _do(state, const ResolveLifeTriggerAction(activateTrigger: true));
      expect(_ids(state.p2.trash), ['x0']);
      expect(state.p2.hand, hasLength(1));
      expect(state.pendingPrompt, isA<LifeTriggerPrompt>());
      state = _do(
        state,
        const ResolveLifeTriggerAction(activateTrigger: false),
      );
      expect(_ids(state.p2.hand), contains('x1'));
      expect(state.pendingPrompt, isNull);
      expect(_ids(state.p2.life), ['x2']);
      expect(_power(state, 'burner'), 6000);
    });

    test('wins against a player without Life', () {
      final state = _use(_withLife(_state(['BURNER']), ['PLAIN']), 'burner');
      expect(state.winner, PlayerSeat.p1);
      expect(state.endReason, EndReason.zeroLifeDamage);
    });

    test('goes along with the damage of an attack', () {
      var state = _withLife(_state(['RAIDER']), ['SPARK', 'PLAIN', 'PLAIN']);
      state = _attack(state, 'raider', 'p2_leader');
      expect(state.pendingPrompt, isA<LifeTriggerPrompt>());
      expect(state.battle, isNotNull);
      state = _do(
        state,
        const ResolveLifeTriggerAction(activateTrigger: false),
      );
      expect(state.p2.life, hasLength(2));
      while (state.battle != null) {
        state = _do(state, const PassCounterStepAction());
      }
      expect(_ids(state.p2.life), ['x2']);
    });

    test('is no battle, whatever the life trigger does', () {
      for (final life in ['PLAIN', 'SPARK']) {
        var state = _withLife(_state(['BURNER', 'WITNESS']), [life, 'PLAIN']);
        state = _use(state, 'burner');
        if (life == 'SPARK') {
          state = _do(
            state,
            const ResolveLifeTriggerAction(activateTrigger: false),
          );
        }
        expect(_ids(state.p2.hand), ['x0', 'x1']);
        // One card for each Life card, and nothing for damage in battle.
        expect(state.p1.hand, hasLength(2));
      }
    });

    test('can be a cost', () {
      final state = _pick(_use(_state(['MARTYR']), 'martyr'), 0);
      expect(state.p1.life, hasLength(3));
      expect(_power(state, 'martyr'), 6000);
    });
  });

  group('revealHand', () {
    test('shows a hand, and its effects follow if a card fits', () {
      for (final (id, power) in [('GIANT', 6000), ('SMALL', 5000)]) {
        var state = _state(['SPY']);
        state = state.withBoard(
          .p2,
          state.p2.copyWith(
            hand: [CardInstance(instanceId: 'h', cardId: id)],
          ),
        );
        final after = _use(state, 'spy');
        expect(_power(after, 'spy'), power);
        expect(
          after.log.where((e) => e.type == 'cardsRevealed').single.message,
          contains(id),
        );
        expect(after.p2.hand, state.p2.hand);
      }
    });

    test('shows some at random, and nothing of an empty hand', () {
      var state = _use(_state(['PEEKER'], cards: 3), 'peeker');
      expect(state.log.last.message, 'P2 revealed PLAIN (PLAIN).');
      expect(state.log.last.revealedCardIds, ['PLAIN']);
      expect(_ids(state.p2.hand), ['p2_h0', 'p2_h1', 'p2_h2']);
      state = _use(_state(['PEEKER']), 'peeker');
      expect(state.log.last.type, isNot('cardsRevealed'));
    });
  });

  test("the top card of the opponent's deck can be looked at", () {
    final before = _state(['SEER']);
    var state = _use(before, 'seer');
    final prompt = state.pendingPrompt! as ArrangeCardsPrompt;
    expect(prompt.player, PlayerSeat.p1);
    expect(_ids(prompt.cards), ['p2_d0']);
    expect(prompt.toBottom, isFalse);
    expect(
      jsonEncode(projectGameState(state, .p2).toJson()),
      isNot(contains('p2_d0')),
    );
    state = _do(state, const ArrangeCardsAction(top: ['p2_d0']));
    expect(state.p2.deck, before.p2.deck);
    expect(_power(state, 'seer'), 6000);
  });

  group('swapBasePower', () {
    test('gives two cards the power of each other', () {
      var state = _use(
        _state(['TRADER', 'SMALL'], theirs: ['GIANT', 'BURNER']),
        'trader',
      );
      expect(_asked(state).candidateInstanceIds, ['trader', 'small']);
      state = _choose(state, ['small']);
      expect(_asked(state).candidateInstanceIds, ['giant', 'burner']);
      state = _choose(state, ['giant']);
      expect(_power(state, 'small'), 9000);
      expect(_power(state, 'giant'), 2000);
      expect(_power(state, 'burner'), 5000);
    });

    test('never takes the same card twice', () {
      final alone = _use(_state(['MIXER']), 'mixer');
      expect(alone.pendingPrompt, isNull);
      var state = _use(_state(['MIXER', 'SMALL', 'GIANT']), 'mixer');
      state = _choose(state, ['small']);
      expect(_asked(state).candidateInstanceIds, ['mixer', 'giant']);
    });

    test('can be declined', () {
      final state = _choose(
        _use(_state(['TRADER'], theirs: ['GIANT']), 'trader'),
        [],
      );
      expect(state.pendingPrompt, isNull);
      expect(state.powerModifiers, isEmpty);
    });

    test('keeps the highest base power that something gives a card', () {
      final state = _choose(
        _use(_state(['TRADER', 'STATUE'], theirs: ['SMALL']), 'trader'),
        ['statue'],
      );
      expect(_power(state, 'statue'), 8000);
      expect(_power(state, 'small'), 8000);
    });

    test('says over the wire which card is chosen already', () {
      final state = _choose(
        _use(_state(['MIXER', 'SMALL', 'GIANT']), 'mixer'),
        ['small'],
      );
      final effect = _asked(state).pendingEffect;
      expect(
        EffectStep.fromJson(effect.toJson()),
        isA<SwapBasePowerEffect>()
            .having((e) => e.firstId, 'firstId', 'small')
            .having((e) => e.minTargets, 'minTargets', 1),
      );
    });

    test('is used by the solo opponent only to its advantage', () {
      final bot = SoloBot(_catalog);
      var state = _use(
        _state(['TRADER', 'SMALL', 'GIANT'], theirs: ['BURNER', 'SMALLER']),
        'trader',
      );
      state = _do(state, bot.chooseAction(state, .p1));
      state = _do(state, bot.chooseAction(state, .p1));
      expect(_power(state, 'small'), 5000);
      expect(_power(state, 'burner'), 2000);
      expect(_power(state, 'giant'), 9000);
      // A choice of its own card comes second here.
      state = _use(
        _state(['TAKER', 'SMALL', 'CHEAP'], theirs: ['GIANT']),
        'taker',
      );
      state = _do(state, bot.chooseAction(state, .p1));
      state = _do(state, bot.chooseAction(state, .p1));
      expect(_power(state, 'small'), 9000);
      expect(_power(state, 'giant'), 2000);
      state = _use(_state(['TRADER'], theirs: ['SMALLER']), 'trader');
      state = _do(state, bot.chooseAction(state, .p1));
      expect(state.pendingPrompt, isNull);
      expect(state.powerModifiers, isEmpty);
    });
  });

  group('the shown card of the deck', () {
    test('can be played, and then more follows', () {
      final state = _pick(
        _use(_withDeckTop(_state(['CALLER']), .p1, 'SMALL'), 'caller'),
        0,
      );
      expect(_ids(state.p1.characters), ['caller', 'top']);
      expect(_ids(state.p1.deck), isNot(contains('top')));
      expect(_ids(state.p1.deck).first, 'p1_d0');
      expect(_power(state, 'caller'), 6000);
    });

    test('goes where the effect says if it is not played', () {
      final start = _withDeckTop(_state(['CALLER']), .p1, 'SMALL');
      expect(_ids(_pick(_use(start, 'caller'), 1).p1.deck).last, 'top');
      // One that does not fit stays where it is.
      final giant = _withDeckTop(_state(['CALLER']), .p1, 'GIANT');
      expect(_ids(_use(giant, 'caller').p1.deck).first, 'top');
    });
  });

  test('drawsAttacks keeps attacks from all other cards', () {
    List<String> targets(GameState state) => [
      for (final a in _engine.legalActions(state, .p1))
        if (a is DeclareAttackAction && a.attackerInstanceId == 'plain')
          a.targetInstanceId,
    ];
    final state = _rested(
      _state(['PLAIN'], theirs: ['BAIT', 'SMALL']),
      'small',
    );
    expect(targets(state), unorderedEquals(['p2_leader', 'small']));
    final baited = _rested(state, 'bait');
    expect(targets(baited), ['bait']);
    expect(
      _engine
          .applyAction(
            baited,
            .p1,
            const DeclareAttackAction(
              attackerInstanceId: 'plain',
              targetInstanceId: 'p2_leader',
            ),
          )
          .errorOrNull,
      isNotNull,
    );
  });

  test('a whole hand can go back into the deck', () {
    final state = _use(_state(['MIXUP'], cards: 3), 'mixup');
    expect(state.pendingPrompt, isNull);
    expect(state.p2.hand, hasLength(5));
    expect(state.p2.deck, hasLength(18));
    expect(state.p1.hand, hasLength(3));
  });

  for (final difficulty in BotDifficulty.values) {
    test('the ${difficulty.name} solo opponent plays with them', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      var state = _state(
        ['BURNER', 'TRADER', 'SEER', 'CALLER'],
        theirs: ['BAIT', 'RAIDER', 'SPY', 'MIXUP'],
        cards: 3,
      );
      for (var i = 0; i < 100 && !state.isGameOver; i++) {
        final seat = PlayerSeat.values.firstWhere(
          (seat) => _engine.legalActions(state, seat).isNotEmpty,
        );
        state = _do(state, bot.chooseAction(state, seat));
      }
      expect(state.isGameOver || state.turnNumber > 5, isTrue);
      expect(state.log.map((e) => e.sourceInstanceId), contains('burner'));
    });
  }

  test('the solo opponent does not deal itself the last damage', () {
    var state = _state(['MARTYR']);
    state = state.withBoard(.p1, state.p1.copyWith(life: const []));
    final bot = SoloBot(_catalog);
    while (state.activePlayer == .p1 && state.battle == null) {
      state = _do(state, bot.chooseAction(state, .p1));
    }
    expect(state.isGameOver, isFalse);
  });

  test('the loader refuses what makes no sense', () {
    for (final (effect, reason) in <(Map<String, Object?>, String)>[
      ({'kind': 'dealDamage', 'owner': 'any'}, 'one owner'),
      ({'kind': 'dealDamage', 'owner': 'self', 'count': 0}, 'more damage'),
      ({'kind': 'revealHand', 'owner': 'any'}, 'one owner'),
      (
        {'kind': 'revealHand', 'owner': 'self', 'filter': _at('hand')},
        'together',
      ),
      (
        {
          'kind': 'arrangeTopDeck',
          'owner': 'opponent',
          'count': 2,
          'to': 'deckTop',
        },
        'look at the top card',
      ),
      (
        {'kind': 'arrangeTopDeck', 'owner': 'opponent', 'count': 1},
        'look at the top card',
      ),
      (_swap(_at('character'), _at('hand')), 'cards in play'),
      (
        {
          'kind': 'swapBasePower',
          'targets': [_self],
          'duration': 'thisTurn',
        },
        'each of the two',
      ),
      (
        {
          'kind': 'playCard',
          'target': _at('deckTop', 'self', {'chosen': true}),
        },
        'chosen',
      ),
      ({'kind': 'playCard', 'target': _at('deckTop')}, 'revealTopDeck'),
      (
        {
          'kind': 'moveCards',
          'target': _at('hand', 'opponent', {'maxCost': 3}),
          'to': 'trash',
          'allTargets': true,
        },
        'cannot move cards',
      ),
    ]) {
      expect(_problem(_card('X', effects: [effect])), contains(reason));
    }
    final perMoved = {
      'kind': 'draw',
      'count': 1,
      'per': {'of': 'moved'},
    };
    final ko = {'kind': 'koTarget', 'target': _at('character', 'opponent')};
    expect(_problem(_card('X', effects: [ko, perMoved])), isNull);
    for (final effects in [
      [
        ko,
        {
          'kind': 'atEndOfTurn',
          'effects': [perMoved],
        },
      ],
      [
        ko,
        {'kind': 'dealDamage', 'owner': 'opponent'},
        perMoved,
      ],
      [
        ko,
        {
          'kind': 'mayDo',
          'effects': [
            {'kind': 'dealDamage', 'owner': 'self'},
          ],
        },
        perMoved,
      ],
      [
        ko,
        {
          'kind': 'chooseOne',
          'options': [
            {
              'label': 'A',
              'effects': [
                {'kind': 'dealDamage', 'owner': 'self'},
              ],
            },
            {'label': 'B', 'effects': _draw},
          ],
        },
        perMoved,
      ],
    ]) {
      expect(_problem(_card('X', effects: effects)), isNotNull);
    }
  });
}

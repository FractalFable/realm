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

Map<String, Object?> _more(Object target, {int delta = 1000, Object? per}) => {
  'kind': 'modifyPower',
  'target': target,
  'delta': delta,
  'duration': 'thisTurn',
  'minTargets': 1,
  'per': ?per,
};

const _moved = {'of': 'moved'};

final _pack = CardPackManifest.parse(
  jsonEncode({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card('SMALL', more: {'cost': 2, 'power': 2000}),
      _card(
        'TOUGH',
        more: {
          'power': 9000,
          'attributes': ['strike'],
          'traits': ['Royal Guard'],
        },
      ),
      _card(
        'GUARD',
        more: {
          'keywords': ['blocker'],
        },
      ),
      _card(
        'FEAST',
        effects: [
          {
            'kind': 'koTarget',
            'target': _at('character', 'self', {'excludeSelf': true}),
            'maxTargets': 5,
          },
          _more(_self, per: _moved),
        ],
      ),
      _card(
        'STEADY',
        more: {
          'keywords': ['steadfast'],
        },
      ),
      _card(
        'STAND_IN',
        effects: [
          {'kind': 'draw', 'count': 2},
        ],
        ability: {
          'trigger': 'insteadOfKo',
          'by': ['effect'],
        },
      ),
      _card(
        'STORM',
        effects: [
          {'kind': 'koAll', 'target': _at('character', 'opponent')},
          {'kind': 'draw', 'count': 1, 'per': _moved},
        ],
      ),
      _card(
        'FEVER',
        effects: [
          {
            'kind': 'modifyCost',
            'target': _at('character', 'opponent'),
            'delta': -5,
            'duration': 'thisTurn',
          },
          {
            'kind': 'setCost',
            'target': _at('character', 'opponent'),
            'cost': 4,
            'duration': 'thisTurn',
          },
        ],
      ),
      _card(
        'DIVER',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'takeLife', 'all': true, 'orBottom': true},
          ],
        },
      ),
      _card(
        'RENEWER',
        effects: [
          {
            'kind': 'moveCards',
            'target': _at('hand'),
            'to': 'deckShuffled',
            'allTargets': true,
          },
          {'kind': 'draw', 'count': 1, 'per': _moved},
        ],
      ),
      _card(
        'MUSTER',
        effects: [
          {
            'kind': 'draw',
            'count': 1,
            'per': {
              'filter': _at('character', 'self', {'withoutKeyword': 'blocker'}),
            },
          },
          {
            'kind': 'drawThenTrash',
            'drawCount': 0,
            'trashCount': 1,
            'per': _moved,
          },
        ],
      ),
      _card(
        'GIFT',
        effects: [
          {'kind': 'draw', 'count': 2, 'owner': 'opponent'},
          {
            'kind': 'mayDo',
            'chosenBy': 'opponent',
            'effects': [
              {
                'kind': 'addEnergy',
                'owner': 'opponent',
                'count': 1,
                'active': true,
              },
            ],
          },
        ],
      ),
      _card(
        'THREAT',
        effects: [
          {
            'kind': 'mayDo',
            'chosenBy': 'opponent',
            'effects': [
              {
                'kind': 'moveCards',
                'target': _at('life', 'opponent'),
                'to': 'trash',
                'minTargets': 1,
              },
            ],
            'otherwise': [_more(_self, delta: 2000)],
          },
        ],
      ),
      _card(
        'STATUE',
        effects: [
          {
            'kind': 'grantKeyword',
            'target': _self,
            'keyword': 'cannotAttack',
            'against': _at('leader', 'opponent'),
          },
          {
            'kind': 'grantKeyword',
            'target': _self,
            'keyword': 'koProof',
            'against': _at('character', 'opponent', {'maxBasePower': 5000}),
          },
        ],
        ability: {'trigger': 'continuous'},
      ),
      for (final (id, power) in [('HUNTER', 5000), ('GIANT', 8000)])
        _card(
          id,
          effects: [
            {'kind': 'koTarget', 'target': _at('character', 'opponent')},
          ],
          more: {'power': power},
        ),
      _card(
        'WITHERER',
        effects: [
          {
            'kind': 'setPower',
            'target': _at('character', 'opponent'),
            'power': 0,
            'duration': 'thisTurn',
          },
          {
            'kind': 'setCost',
            'target': _at('character', 'opponent'),
            'cost': 0,
            'duration': 'thisTurn',
          },
        ],
      ),
      for (final (id, filter) in [
        ('NO_ABILITY', {'withoutTrigger': 'activateMain'}),
        ('NO_STRIKE', {'withoutAttribute': 'strike'}),
        ('NO_GUARD', {'withoutTraitContains': 'Guard'}),
      ])
        _card(
          id,
          effects: [
            {..._more(_at('character', 'self', filter)), 'allTargets': true},
          ],
        ),
      _card(
        'WATCHER',
        effects: [
          _more(
            _at('leaderOrCharacter', 'opponent', {'attacking': true}),
            delta: -3000,
          ),
          _more(_at('leaderOrCharacter', 'self', {'attacked': true})),
        ],
        ability: {'trigger': 'onOpponentAttack'},
      ),
      _card(
        'HERALD',
        effects: [
          {
            'kind': 'grantKeyword',
            'target': _at('character', 'self', {'triggerCard': true}),
            'keyword': 'rush',
            'duration': 'thisTurn',
            'minTargets': 1,
          },
        ],
        ability: {'trigger': 'onCharacterPlayed', 'watch': _at('character')},
      ),
      _card(
        'MARTYR',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'trashLife', 'all': true},
          ],
        },
      ),
      _card(
        'PILGRIM',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'takeLife', 'all': true},
          ],
        },
      ),
      _card(
        'HUMBLE',
        effects: _draw,
        ability: {
          'conditions': [
            {'kind': 'count', 'of': 'lifeAndHand', 'max': 5},
          ],
        },
      ),
      _card(
        'PLANNER',
        effects: [
          {'kind': 'arrangeTopDeck', 'count': 3, 'to': 'deckTop'},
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

GameState _pick(GameState state, int option) =>
    _do(state, ChooseOptionAction(option));

/// The first player's [attacker] attacks [target] of the second player.
GameState _attack(GameState state, String attacker, String target) => _do(
  state,
  DeclareAttackAction(attackerInstanceId: attacker, targetInstanceId: target),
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

void main() {
  group('amounts for the cards that were moved', () {
    test('count what is K.O.d', () {
      var state = _use(_state(['FEAST', 'PLAIN', 'SMALL', 'TOUGH']), 'feast');
      state = _choose(state, ['plain', 'small']);
      expect(_power(state, 'feast'), 7000);
    });

    test('are none if nothing was chosen, also after an earlier one', () {
      var state = _state(['FEAST', 'PLAIN']).copyWith(moved: 3);
      state = _choose(_use(state, 'feast'), []);
      expect(_power(state, 'feast'), 5000);
      state = _use(_state(['FEAST']).copyWith(moved: 3), 'feast');
      expect(_power(state, 'feast'), 5000);
    });

    test('count cards that are shuffled into the deck', () {
      final before = _state(['RENEWER'], hand: ['SMALL', 'TOUGH'], cards: 2);
      final state = _use(before, 'renewer');
      expect(state.p1.hand, hasLength(4));
      expect(state.p1.deck, hasLength(20));
      expect(state.rngState, isNot(before.rngState));
      expect(
        {..._ids(state.p1.hand), ..._ids(state.p1.deck)},
        {..._ids(before.p1.hand), ..._ids(before.p1.deck)},
      );
      expect(_ids(_use(before, 'renewer').p1.deck), _ids(state.p1.deck));
    });

    test('leave out what stayed or was replaced', () {
      final state = _use(
        _state(['STORM'], theirs: ['STEADY', 'STAND_IN', 'PLAIN']),
        'storm',
      );
      expect(_ids(state.p2.characters), ['steady', 'stand_in']);
      expect(state.p2.hand, hasLength(2));
      expect(state.p1.hand, hasLength(1));
    });

    test('count what was drawn', () {
      final state = _use(_state(['MUSTER', 'PLAIN', 'GUARD']), 'muster');
      expect(state.p1.hand, hasLength(2));
      expect(_asked(state).minTargets, 2);
    });
  });

  group('a choice of the opponent', () {
    test('comes with cards and Energy for them', () {
      final asked = _use(_state(['GIFT']), 'gift');
      expect(asked.p2.hand, hasLength(2));
      expect(asked.p1.hand, isEmpty);
      expect(asked.pendingPrompt!.player, PlayerSeat.p2);
      final yes = _pick(asked, 0);
      expect((yes.p2.activeEnergy, yes.p2.energyDeck), (4, 4));
      expect(yes.p1.activeEnergy, 3);
      expect(_pick(asked, 1).p2.activeEnergy, 3);
    });

    test('has something else follow if they do not', () {
      final asked = _use(_state(['THREAT']), 'threat');
      final yes = _pick(asked, 0);
      expect(yes.p2.life, hasLength(3));
      expect(_power(yes, 'threat'), 5000);
      final no = _pick(asked, 1);
      expect(no.p2.life, hasLength(4));
      expect(_power(no, 'threat'), 7000);
    });

    test('is not asked for if they cannot', () {
      var state = _state(['THREAT']);
      state = state.withBoard(.p2, state.p2.copyWith(life: const []));
      state = _use(state, 'threat');
      expect(state.pendingPrompt, isNull);
      expect(_power(state, 'threat'), 7000);
    });

    test('is one that the solo opponent can make', () {
      final asked = _use(_state(['THREAT']), 'threat');
      expect(
        SoloBot(_catalog).chooseAction(asked, .p2),
        isA<ChooseOptionAction>(),
      );
    });
  });

  group('against', () {
    test('keeps an attack from some cards only', () {
      var state = _state(['STATUE'], theirs: ['SMALL']);
      state = state.withBoard(
        .p2,
        state.p2.copyWith(
          characters: [
            for (final c in state.p2.characters) c.copyWith(rested: true),
          ],
        ),
      );
      final targets = [
        for (final a in _engine.legalActions(state, .p1))
          if (a is DeclareAttackAction && a.attackerInstanceId == 'statue')
            a.targetInstanceId,
      ];
      expect(targets, ['small']);
      expect(
        _engine
            .applyAction(
              state,
              .p1,
              const DeclareAttackAction(
                attackerInstanceId: 'statue',
                targetInstanceId: 'p2_leader',
              ),
            )
            .errorOrNull
            ?.code,
        RuleErrorCode.invalidAttackTarget,
      );
    });

    test('saves from the effects of some cards only', () {
      for (final (id, isGone) in [('HUNTER', false), ('GIANT', true)]) {
        final state = _use(_state([id], theirs: ['STATUE']), id.toLowerCase());
        final after = state.pendingPrompt == null
            ? state
            : _choose(state, ['statue']);
        expect(after.findInPlay('statue') == null, isGone, reason: id);
      }
    });
  });

  test('setPower and setCost change what is there at that moment', () {
    var state = _use(_state(['WITHERER'], theirs: ['TOUGH']), 'witherer');
    while (state.pendingPrompt != null) {
      state = _choose(state, ['tough']);
    }
    expect(_power(state, 'tough'), 0);
    expect(state.effectiveCost(state.findInPlay('tough')!.$2, _catalog), 0);
    state = _do(state, const EndMainPhaseAction());
    expect(_power(state, 'tough'), 9000);
  });

  test('setCost does not depend on a cost below nothing', () {
    var state = _use(_state(['FEVER'], theirs: ['TOUGH']), 'fever');
    while (state.pendingPrompt != null) {
      state = _choose(state, ['tough']);
    }
    expect(state.effectiveCost(state.findInPlay('tough')!.$2, _catalog), 4);
  });

  test('filters can say what a card must not have', () {
    const cards = ['PLAIN', 'TOUGH', 'FEAST'];
    for (final (id, stronger) in [
      ('NO_ABILITY', {'plain', 'tough'}),
      ('NO_STRIKE', {'plain', 'feast', 'no_strike'}),
      ('NO_GUARD', {'plain', 'feast', 'no_guard'}),
    ]) {
      final before = _state([id, ...cards]);
      final after = _use(before, id.toLowerCase());
      expect(
        {
          for (final card in after.p1.characters)
            if (_power(after, card.instanceId) >
                _power(before, card.instanceId))
              card.instanceId,
        },
        stronger,
        reason: id,
      );
    }
  });

  test('filters can name the two cards of an attack', () {
    final state = _attack(
      _state(['PLAIN', 'SMALL'], theirs: ['WATCHER'], cards: 1),
      'plain',
      'p2_leader',
    );
    expect(_power(state, 'plain'), 2000);
    expect(_power(state, 'small'), 2000);
    expect(_power(state, 'p2_leader'), 6000);
    expect(_power(state, 'watcher'), 5000);
  });

  test('triggerCard is the card that a reaction is about', () {
    var state = _state(['HERALD'], hand: ['SMALL', 'PLAIN']);
    state = _do(state, const PlayCardAction(handInstanceId: 'h_small'));
    bool rushes(String id) =>
        state.hasKeyword(state.findInPlay(id)!.$2, .rush, _catalog);
    expect(rushes('h_small'), isTrue);
    expect(rushes('herald'), isFalse);
  });

  test('all Life cards can be a cost', () {
    final trashed = _use(_state(['MARTYR']), 'martyr');
    expect((trashed.p1.life.length, trashed.p1.trash.length), (0, 4));
    final taken = _use(_state(['PILGRIM']), 'pilgrim');
    expect((taken.p1.life.length, taken.p1.hand.length), (0, 5));
    final either = _use(_state(['DIVER']), 'diver');
    expect((either.p1.life.length, either.p1.hand.length), (0, 5));
    final empty = _state(['PILGRIM', 'MARTYR']);
    final none = empty.withBoard(.p1, empty.p1.copyWith(life: const []));
    expect(_canUse(none, 'pilgrim'), isFalse);
    expect(_canUse(none, 'martyr'), isFalse);
  });

  test('lifeAndHand counts both', () {
    expect(_canUse(_state(['HUMBLE'], cards: 1), 'humble'), isTrue);
    expect(_canUse(_state(['HUMBLE'], cards: 2), 'humble'), isFalse);
  });

  test('cards can be arranged without the bottom of the deck', () {
    final state = _use(_state(['PLANNER']), 'planner');
    final prompt = state.pendingPrompt! as ArrangeCardsPrompt;
    expect(prompt.toBottom, isFalse);
    expect(prompt.cards, hasLength(3));
  });

  for (final difficulty in BotDifficulty.values) {
    test('the ${difficulty.name} solo opponent plays with them', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      var state = _state(
        ['FEAST', 'STATUE', 'THREAT', 'WITHERER'],
        theirs: ['WATCHER', 'GIFT', 'RENEWER', 'PILGRIM'],
        hand: ['SMALL', 'HERALD'],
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

  test('the loader refuses what makes no sense', () {
    String? of(
      Map<String, Object?> effect, [
      Map<String, Object?> ability = const {},
    ]) => _problem(_card('X', effects: [effect], ability: ability));
    expect(
      of(
        {..._more(_self, per: _moved), 'duration': 'continuous'}
          ..remove('minTargets'),
        {'trigger': 'continuous'},
      ),
      contains('no step before'),
    );
    expect(of({'kind': 'draw', 'count': 1, 'per': _moved}), isNotNull);
    expect(
      of(_more(_at('character', 'self', {'triggerCard': true}))),
      isNotNull,
    );
    expect(of({'kind': 'draw', 'count': 1, 'owner': 'any'}), isNotNull);
    expect(
      of({
        'kind': 'setPower',
        'target': _self,
        'power': 0,
        'duration': 'continuous',
      }),
      contains('one moment'),
    );
    expect(
      of({
        'kind': 'moveCards',
        'target': _at('life'),
        'to': 'deckShuffled',
        'minTargets': 1,
      }),
      contains('pile'),
    );
    expect(
      of({
        'kind': 'grantKeyword',
        'target': _self,
        'keyword': 'rush',
        'duration': 'thisTurn',
        'against': _at('leader', 'opponent'),
      }),
      contains('against'),
    );
  });
}

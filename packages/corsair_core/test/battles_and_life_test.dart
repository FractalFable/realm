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
final _foe = _at('character', 'opponent', {'inBattleWithSelf': true});
final _shown = _at('life', 'self', {'chosen': true});

List<Map<String, Object?>> _stronger([int delta = 1000]) => [
  {
    'kind': 'modifyPower',
    'target': _self,
    'delta': delta,
    'duration': 'thisTurn',
    'minTargets': 1,
  },
];

Map<String, Object?> _playShown([List<Map<String, Object?>>? ifDone]) => {
  'kind': 'mayDo',
  'effects': [
    {'kind': 'playCard', 'target': _shown, 'minTargets': 1},
  ],
  'ifDone': ?ifDone,
};

final _pack = CardPackManifest.parse(
  jsonEncode({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card('GIANT', more: {'cost': 7}),
      _card('SMALL', more: {'cost': 2, 'power': 2000}),
      _card(
        'TOUGH',
        more: {
          'power': 9000,
          'attributes': ['strike'],
        },
      ),
      _card(
        'GUARD',
        more: {
          'power': 6000,
          'attributes': ['strike'],
          'keywords': ['blocker'],
        },
      ),
      _card(
        'SPELL',
        effects: _draw,
        ability: {'trigger': 'onPlay'},
        more: {'type': 'event', 'power': null, 'cost': 4},
      ),
      _card(
        'DIVINER',
        effects: [
          {
            'kind': 'revealTopLife',
            'filter': _at('life', 'self', {'maxCost': 5}),
            'effects': [_playShown(_stronger())],
          },
        ],
      ),
      _card(
        'HEIR',
        effects: [
          {
            'kind': 'revealTopLife',
            'filter': _at('life'),
            'effects': [
              {
                'kind': 'playCard',
                'target': _shown,
                'minTargets': 1,
                'then': [
                  {
                    'kind': 'modifyPower',
                    'target': _self,
                    'delta': 1000,
                    'duration': 'thisTurn',
                    'per': {'of': 'chosenCost'},
                    'minTargets': 1,
                  },
                ],
              },
            ],
          },
        ],
      ),
      for (final id in ['LEFT', 'RIGHT'])
        _card(
          id,
          effects: [
            {
              'kind': 'redirectAttack',
              'target': _at('character', 'self', {'excludeSelf': true}),
              'minTargets': 1,
            },
          ],
          ability: {
            'trigger': 'onBattle',
            'watch': _at('character', 'opponent'),
          },
        ),
      _card(
        'WEIGHER',
        effects: [
          {
            'kind': 'revealTopLife',
            'filter': _at('life'),
            'effects': [
              {
                'kind': 'modifyPower',
                'target': _self,
                'delta': 1000,
                'duration': 'thisTurn',
                'per': {'of': 'chosenCost'},
                'minTargets': 1,
              },
            ],
          },
        ],
      ),
      _card(
        'TAXER',
        effects: [
          {
            'kind': 'withTarget',
            'target': _at('character', 'opponent'),
            'maxTargets': 2,
            'effects': [
              {
                'kind': 'modifyPower',
                'target': _self,
                'delta': 1000,
                'duration': 'thisTurn',
                'per': {'of': 'chosenCost', 'every': 2},
                'minTargets': 1,
              },
            ],
          },
        ],
      ),
      _card(
        'RICH',
        effects: _draw,
        ability: {
          'conditions': [
            {'kind': 'count', 'of': 'characterCost', 'min': 8},
          ],
        },
      ),
      _card(
        'MOURNER',
        effects: _draw,
        ability: {'trigger': 'onLifeLost', 'watch': _at('life')},
      ),
      _card(
        'FENCER',
        effects: _stronger(3000),
        ability: {
          'trigger': 'onBattle',
          'watch': _at('character', 'any', {'requiredAttribute': 'strike'}),
        },
      ),
      _card(
        'SWEEPER',
        effects: [
          {
            'kind': 'moveCards',
            'target': _foe,
            'to': 'deckBottom',
            'minTargets': 1,
          },
        ],
        ability: {
          'trigger': 'onBattleEnd',
          'watch': _at('character', 'opponent', {'maxCost': 5}),
        },
      ),
      _card(
        'SPENT',
        effects: [
          {'kind': 'koTarget', 'target': _self, 'minTargets': 1},
        ],
        ability: {
          'trigger': 'onBattleEnd',
          'watch': _at('character', 'opponent'),
        },
        more: {'power': 7000},
      ),
      _card(
        'ECHO',
        effects: [
          {
            'kind': 'activateEvent',
            'target': _at('trash', 'self', {'maxBaseCost': 7}),
          },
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

void main() {
  group('the top Life card', () {
    test('can be played, and then more follows', () {
      var state = _use(_state(['DIVINER'], life: ['SMALL']), 'diviner');
      expect(state.pendingPrompt, isA<ChooseOptionPrompt>());
      state = _pick(state, 0);
      expect(_ids(state.p1.characters), ['diviner', 'l_small']);
      expect(_ids(state.p1.life), isNot(contains('l_small')));
      expect(_power(state, 'diviner'), 6000);
      expect(state.findInPlay('l_small')!.$2.turnPlayed, 5);
    });

    test('stays there if its player does not want it', () {
      final before = _state(['DIVINER'], life: ['SMALL']);
      final state = _pick(_use(before, 'diviner'), 1);
      expect(state.p1.life, before.p1.life);
      expect(_power(state, 'diviner'), 5000);
    });

    test('stays there if it cannot be played or does not fit', () {
      for (final id in ['SPELL', 'GIANT']) {
        final before = _state(['DIVINER'], life: [id]);
        final state = _use(before, 'diviner');
        expect(state.pendingPrompt, isNull);
        expect(state.p1.life, before.p1.life);
      }
    });

    test('is lost for those who react to that', () {
      final state = _pick(
        _use(_state(['DIVINER', 'MOURNER'], life: ['SMALL']), 'diviner'),
        0,
      );
      expect(state.p1.hand, hasLength(1));
    });

    test('can make room when all places are taken', () {
      final full = _state(
        ['DIVINER', 'PLAIN', 'TOUGH', 'GUARD', 'WEIGHER'],
        life: ['SMALL'],
      );
      var state = _pick(_use(full, 'diviner'), 0);
      expect(_asked(state).candidateInstanceIds, hasLength(5));
      state = _choose(state, ['plain']);
      expect(_ids(state.p1.trash), ['plain']);
      expect(_ids(state.p1.characters), contains('l_small'));
      expect(_power(state, 'diviner'), 6000);
    });

    test('counts with what it costs', () {
      final state = _use(_state(['WEIGHER'], life: ['SPELL']), 'weigher');
      expect(_power(state, 'weigher'), 9000);
      expect(_ids(state.p1.life).first, 'l_spell');
    });

    test('counts with what it costs once it is played, too', () {
      final state = _use(_state(['HEIR'], life: ['SMALL']), 'heir');
      expect(_ids(state.p1.characters), ['heir', 'l_small']);
      expect(_power(state, 'heir'), 7000);
    });

    test('does nothing without Life', () {
      var state = _state(['WEIGHER']);
      state = state.withBoard(.p1, state.p1.copyWith(life: const []));
      expect(_power(_use(state, 'weigher'), 'weigher'), 5000);
    });

    test('is played by the solo opponent', () {
      final state = _use(_state(['DIVINER'], life: ['SMALL']), 'diviner');
      expect(
        SoloBot(_catalog).chooseAction(state, .p1),
        isA<ChooseOptionAction>().having((a) => a.index, 'index', 0),
      );
    });
  });

  test('chosenCost adds up all cards that were chosen', () {
    final state = _choose(
      _use(_state(['TAXER'], theirs: ['PLAIN', 'SMALL']), 'taxer'),
      ['plain', 'small'],
    );
    expect(_power(state, 'taxer'), 7000);
  });

  test('characterCost adds up what the Characters cost', () {
    expect(_canUse(_state(['RICH', 'PLAIN']), 'rich'), isFalse);
    expect(_canUse(_state(['RICH', 'PLAIN', 'SMALL']), 'rich'), isTrue);
  });

  group('onBattle', () {
    test('is about the card that is attacked', () {
      final state = _attack(
        _rested(_state(['FENCER'], theirs: ['TOUGH'], cards: 1), 'tough'),
        'fencer',
        'tough',
      );
      expect(state.battle!.step, BattleStep.counter);
      expect(_power(state, 'fencer'), 8000);
    });

    test('is about the attacker, too', () {
      final state = _attack(
        _rested(_state(['TOUGH'], theirs: ['FENCER'], cards: 1), 'fencer'),
        'tough',
        'fencer',
      );
      expect(_power(state, 'fencer'), 8000);
    });

    test('waits for a block, and is about the blocker then', () {
      var state = _attack(
        _rested(
          _state(['FENCER'], theirs: ['TOUGH', 'GUARD'], cards: 1),
          'tough',
        ),
        'fencer',
        'tough',
      );
      expect(state.battle!.step, BattleStep.block);
      expect(_power(state, 'fencer'), 5000);
      state = _do(
        state,
        const DeclareBlockerAction(blockerInstanceId: 'guard'),
      );
      expect(_power(state, 'fencer'), 8000);
    });

    test('comes once for each target, so an attack cannot turn forever', () {
      final state = _attack(
        _rested(_state(['PLAIN'], theirs: ['LEFT', 'RIGHT'], cards: 1), 'left'),
        'plain',
        'left',
      );
      expect(state.battle!.step, BattleStep.counter);
      expect(state.battle!.targetInstanceId, 'left');
    });

    test('is not about other cards', () {
      final state = _attack(
        _rested(_state(['FENCER'], theirs: ['SMALL'], cards: 1), 'small'),
        'fencer',
        'small',
      );
      expect(_power(state, 'fencer'), 5000);
    });
  });

  group('onBattleEnd', () {
    GameState fight(List<String> mine, List<String> theirs) {
      final target = theirs.first.toLowerCase();
      var state = _attack(
        _rested(_state(mine, theirs: theirs, cards: 1), target),
        mine.first.toLowerCase(),
        target,
      );
      while (state.battle != null && state.pendingPrompt == null) {
        state = _do(state, const PassCounterStepAction());
      }
      return state;
    }

    test('does something to the card that the attack left there', () {
      final state = fight(['SWEEPER'], ['TOUGH']);
      expect(state.battle, isNull);
      expect(_ids(state.p2.deck).last, 'tough');
      expect(state.p2.characters, isEmpty);
    });

    test('works for the card under attack', () {
      final state = fight(['PLAIN'], ['SWEEPER', 'TOUGH']);
      // The attack was strong enough, so it is gone by then.
      expect(_ids(state.p2.trash), ['sweeper']);
      expect(_ids(state.p1.characters), ['plain']);
      final other = fight(['SMALL'], ['SWEEPER']);
      expect(_ids(other.p1.deck).last, 'small');
    });

    test('comes even if the other card is gone', () {
      final state = fight(['SPENT'], ['SMALL']);
      expect(_ids(state.p2.trash), ['small']);
      expect(_ids(state.p1.trash), ['spent']);
      expect(state.battle, isNull);
    });

    test('does not come after an attack on a Leader', () {
      var state = _attack(_state(['SPENT'], cards: 1), 'spent', 'p2_leader');
      state = _do(state, const PassCounterStepAction());
      expect(state.battle, isNull);
      expect(_ids(state.p1.characters), ['spent']);
    });
  });

  test('activateEvent can use an Event from the trash', () {
    final state = _use(_state(['ECHO'], trash: ['SMALL', 'SPELL']), 'echo');
    expect(state.p1.hand, hasLength(1));
    expect(_ids(state.p1.trash), ['t_small', 't_spell']);
    // The table finds the card in this text.
    final entry = state.log.firstWhere((entry) => entry.type == 'cardPlayed');
    expect(entry.message, contains(_catalog.require('SPELL').nameWithId));
  });

  for (final difficulty in BotDifficulty.values) {
    test('the ${difficulty.name} solo opponent plays with them', () {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      var state = _state(
        ['FENCER', 'SWEEPER', 'DIVINER', 'ECHO'],
        theirs: ['GUARD', 'SPENT', 'WEIGHER', 'TAXER'],
        life: ['SMALL'],
        trash: ['SPELL'],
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
    Map<String, Object?> one(
      Map<String, Object?> effect, {
      Map<String, Object?> more = const {},
      Map<String, Object?> ability = const {},
    }) => _card('X', effects: [effect], more: more, ability: ability);
    final play = {'kind': 'playCard', 'target': _at('life')};
    expect(_problem(one(play)), contains('revealTopLife'));
    expect(
      _problem(one({'kind': 'playCard', 'target': _shown})),
      contains('right within "revealTopLife"'),
    );
    expect(
      _problem(
        one({
          'kind': 'revealTopLife',
          'filter': _at('life'),
          'effects': <Object>[],
        }),
      ),
      isNotNull,
    );
    expect(
      _problem(
        one(
          {'kind': 'activateEvent', 'target': _at('trash')},
          more: {'type': 'event', 'power': null},
          ability: {'trigger': 'onPlay'},
        ),
      ),
      contains('from the trash'),
    );
    expect(
      _problem(
        one(
          {'kind': 'activateEvent', 'target': _at('trash'), 'minTargets': 1},
          ability: {'trigger': 'onEventPlayed', 'watch': _at('trash', 'any')},
        ),
      ),
      contains('oncePerTurn'),
    );
    expect(
      _problem(
        one({
          'kind': 'withTarget',
          'target': _at('character', 'opponent'),
          'effects': [
            {'kind': 'playCard', 'target': _shown},
          ],
        }),
      ),
      contains('right within "revealTopLife"'),
    );
    expect(
      _problem(_card('X', effects: _draw, ability: {'trigger': 'onBattle'})),
      contains('watch'),
    );
    expect(
      _problem(
        one({
          'kind': 'modifyPower',
          'target': _self,
          'delta': 1,
          'duration': 'thisTurn',
          'per': {'of': 'chosenCost'},
        }),
      ),
      contains('chosen'),
    );
  });
}

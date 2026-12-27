import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _card(
  String id, [
  List<Map<String, Object?>>? effects,
  Map<String, Object?> more = const {},
]) => {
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
        'oncePerTurn': true,
        'effects': effects,
      },
    ],
  ...more,
};

Map<String, Object?> _pack(List<Map<String, Object?>> cards) => {
  'packId': 'test',
  'name': 'Test',
  'version': '1',
  'cards': [
    _card('LEAD', null, {'type': 'leader', 'life': 4, 'cost': null}),
    _card('PLAIN'),
    ...cards,
  ],
};

const _leader = {'owner': 'self', 'zone': 'leader'};
const _mine = {'owner': 'self', 'zone': 'leaderOrCharacter'};

/// What each card does, always "up to" its count.
const _effects = {
  'ADD': {'kind': 'addEnergy', 'count': 2, 'active': false},
  'WAKE': {'kind': 'setEnergyActive', 'count': 5},
  'REST': {'kind': 'restEnergyCards', 'owner': 'opponent', 'count': 1},
  'BURN': {'kind': 'trashTopLife', 'targetOwner': 'opponent', 'count': 2},
  'HEAL': {'kind': 'recoverLife', 'count': 1},
  'DRAW': {'kind': 'draw', 'count': 2},
  'GIFT': {'kind': 'attachRestedEnergy', 'target': _mine, 'count': 2},
  'SPREAD': {
    'kind': 'attachRestedEnergy',
    'target': _mine,
    'count': 2,
    'allTargets': true,
  },
  'SHIFT': {
    'kind': 'attachEnergy',
    'from': 'attachedEnergy',
    'target': _leader,
    'count': 2,
  },
  'CHOOSE': {
    'kind': 'attachEnergy',
    'from': 'restedEnergy',
    'target': _mine,
    'count': 1,
  },
  'FORCE': {
    'kind': 'attachEnergy',
    'owner': 'opponent',
    'from': 'restedEnergy',
    'target': {'owner': 'opponent', 'zone': 'leader'},
    'count': 1,
  },
};

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.parse(
    jsonEncode(
      _pack([
        for (final MapEntry(:key, :value) in _effects.entries)
          _card(key, [
            {...value, 'upTo': true},
            {
              'kind': 'grantKeyword',
              'target': _leader,
              'keyword': 'banish',
              'duration': 'thisTurn',
              'minTargets': 1,
            },
          ]),
        _card('MUST', [_effects['ADD']!]),
      ]),
    ),
  ),
);
final _engine = GameEngine(_catalog);

/// [id] is in play for the first player. Both have 3 active and 2 rested
/// Energy, and [energyDeck] more.
GameState _state(
  String id, {
  int energyDeck = 5,
  int rested = 2,
  int attached = 0,
  bool hasOther = false,
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
    characters: [
      if (seat == .p1)
        CardInstance(
          instanceId: 'it',
          cardId: id,
          turnPlayed: 1,
          attachedEnergy: attached,
        ),
      if (seat == .p1 && hasOther)
        CardInstance(
          instanceId: 'other',
          cardId: 'PLAIN',
          turnPlayed: 1,
          attachedEnergy: 2,
        ),
    ],
    hand: const [],
    activeEnergy: 3,
    restedEnergy: rested,
    energyDeck: energyDeck,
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
  final result = _engine.applyAction(state, .p1, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _use(GameState state) => _do(
  state,
  const ActivateAbilityAction(sourceInstanceId: 'it', abilityId: 'a'),
);

List<String> _labels(GameState state) {
  final prompt = state.pendingPrompt! as ChooseOptionPrompt;
  expect(prompt.howMany, isTrue);
  expect(prompt.player, PlayerSeat.p1);
  return prompt.labels;
}

/// [state] after the player has chosen what [label] says. The effect that
/// comes next must follow in every case.
GameState _pick(GameState state, String label) {
  final next = _do(state, ChooseOptionAction(_labels(state).indexOf(label)));
  if (next.pendingPrompt == null) {
    expect(next.hasKeyword(next.p1.leader, .banish, _catalog), isTrue);
  }
  return next;
}

GameState _target(GameState state, List<String> ids) =>
    _do(state, SelectTargetsAction(targetInstanceIds: ids));

int _on(GameState state, String id) => state.findInPlay(id)!.$2.attachedEnergy;

void main() {
  group('"up to" asks how many', () {
    test('Energy from the Energy Deck', () {
      final asked = _use(_state('ADD'));
      expect(_labels(asked), ['Add 2 Energy', 'Add 1 Energy', 'Add no Energy']);
      for (final (label, count) in [
        ('Add 2 Energy', 2),
        ('Add 1 Energy', 1),
        ('Add no Energy', 0),
      ]) {
        final board = _pick(asked, label).p1;
        expect((board.restedEnergy, board.energyDeck), (2 + count, 5 - count));
      }
    });

    test('never more than there is, and not at all for nothing', () {
      expect(_labels(_use(_state('ADD', energyDeck: 1))), [
        'Add 1 Energy',
        'Add no Energy',
      ]);
      final none = _use(_state('ADD', energyDeck: 0));
      expect(none.pendingPrompt, isNull);
      expect(none.hasKeyword(none.p1.leader, .banish, _catalog), isTrue);
    });

    test('without "up to", it does as much as it can', () {
      final done = _use(_state('MUST'));
      expect(done.pendingPrompt, isNull);
      expect(done.p1.restedEnergy, 4);
    });

    test('Energy that turns active, and that of the opponent', () {
      final wake = _use(_state('WAKE'));
      expect(_labels(wake), [
        'Set 2 Energy active',
        'Set 1 Energy active',
        'Set no Energy active',
      ]);
      expect(_pick(wake, 'Set 1 Energy active').p1.activeEnergy, 4);
      expect(_pick(wake, 'Set no Energy active').p1.activeEnergy, 3);
      final rest = _use(_state('REST'));
      expect(_labels(rest), ['Rest 1 Energy', 'Rest no Energy']);
      expect(_pick(rest, 'Rest 1 Energy').p2.activeEnergy, 2);
      expect(_pick(rest, 'Rest no Energy').p2.activeEnergy, 3);
    });

    test('Life of either player, and cards to draw', () {
      final burn = _use(_state('BURN'));
      expect(_labels(burn), ['Trash 2 Life', 'Trash 1 Life', 'Trash no Life']);
      expect(_pick(burn, 'Trash 1 Life').p2.life, hasLength(3));
      expect(_pick(burn, 'Trash no Life').p2.life, hasLength(4));
      final heal = _use(_state('HEAL'));
      expect(_labels(heal), ['Add 1 card to Life', 'Add no cards to Life']);
      expect(_pick(heal, 'Add 1 card to Life').p1.life, hasLength(5));
      expect(_pick(heal, 'Add no cards to Life').p1.life, hasLength(4));
      final draw = _use(_state('DRAW'));
      expect(_labels(draw), ['Draw 2 cards', 'Draw 1 card', 'Draw no cards']);
      expect(_pick(draw, 'Draw 1 card').p1.hand, hasLength(1));
      expect(_pick(draw, 'Draw no cards').p1.hand, isEmpty);
    });
  });

  group('attached Energy', () {
    test('first the card, then how much', () {
      final asked = _use(_state('GIFT'));
      expect(_on(_target(asked, []), 'it'), 0);
      final amount = _target(asked, ['it']);
      expect(_labels(amount), [
        'Attach 2 Energy',
        'Attach 1 Energy',
        'Attach no Energy',
      ]);
      expect(_on(_pick(amount, 'Attach 2 Energy'), 'it'), 2);
      final one = _pick(amount, 'Attach 1 Energy');
      expect((_on(one, 'it'), one.p1.restedEnergy), (1, 1));
      expect(_on(_pick(amount, 'Attach no Energy'), 'it'), 0);
    });

    test('one question is enough if there is only one', () {
      for (final asked in [
        _use(_state('GIFT', rested: 1)),
        _use(_state('CHOOSE')),
      ]) {
        expect((asked.pendingPrompt! as SelectTargetsPrompt).minTargets, 0);
        final done = _target(asked, ['it']);
        expect(done.pendingPrompt, isNull);
        expect(_on(done, 'it'), 1);
        final none = _target(asked, []);
        expect(none.pendingPrompt, isNull);
        expect(_on(none, 'it'), 0);
      }
    });

    test('for each card, the player says which get some, and how much', () {
      final asked = _use(_state('SPREAD'));
      expect((asked.pendingPrompt! as SelectTargetsPrompt).minTargets, 0);
      final chosen = _target(asked, ['p1_leader', 'it']);
      final done = _pick(chosen, 'Attach 1 Energy');
      expect(done.pendingPrompt, isNull);
      expect((_on(done, 'p1_leader'), _on(done, 'it')), (1, 1));
    });

    test('each question names its card', () {
      final asked = _use(_state('SPREAD', rested: 4));
      final leader = _target(asked, ['p1_leader', 'it']);
      String? card(GameState state) =>
          (state.pendingPrompt! as ChooseOptionPrompt).targetId;
      expect(card(leader), 'p1_leader');
      final it = _pick(leader, 'Attach 2 Energy');
      expect(card(it), 'it');
      final seen = ProjectedGameState.fromJson(
        projectGameState(it, .p1).toJson(),
      );
      expect(
        ((seen.pendingPrompt! as VisiblePrompt).prompt as ChooseOptionPrompt)
            .targetId,
        'it',
      );
      final done = _pick(it, 'Attach no Energy');
      expect((_on(done, 'p1_leader'), _on(done, 'it')), (2, 0));
    });

    test('from other cards, exactly as much as the player says', () {
      final amount = _use(_state('SHIFT', attached: 3));
      final done = _pick(amount, 'Attach 1 Energy');
      expect((_on(done, 'p1_leader'), _on(done, 'it')), (1, 2));
      final both = _pick(amount, 'Attach 2 Energy');
      expect((_on(both, 'p1_leader'), _on(both, 'it')), (2, 1));
    });

    test('from which other card, after how much', () {
      final amount = _use(_state('SHIFT', attached: 1, hasOther: true));
      final from = _pick(amount, 'Attach 1 Energy');
      expect(
        (from.pendingPrompt! as SelectTargetsPrompt).candidateInstanceIds,
        ['it', 'other'],
      );
      expect((from.pendingPrompt! as SelectTargetsPrompt).minTargets, 1);
      final done = _target(from, ['other']);
      expect(done.pendingPrompt, isNull);
      expect(
        [
          for (final id in ['p1_leader', 'it', 'other']) _on(done, id),
        ],
        [1, 1, 1],
      );
      final none = _pick(amount, 'Attach no Energy');
      expect(none.pendingPrompt, isNull);
      expect(_on(none, 'p1_leader'), 0);
    });

    test('a card that nobody chose can still get none', () {
      final asked = _use(_state('FORCE'));
      expect(_labels(asked), ['Attach 1 Energy', 'Attach no Energy']);
      expect(_on(_pick(asked, 'Attach 1 Energy'), 'p2_leader'), 1);
      expect(_on(_pick(asked, 'Attach no Energy'), 'p2_leader'), 0);
    });
  });

  test('the bot takes as many as it can, or none if that hurts', () {
    final bot = SoloBot(_catalog);
    GameAction answer(GameState state) => bot.chooseAction(state, .p1);
    for (final id in ['ADD', 'WAKE', 'REST', 'BURN', 'HEAL', 'DRAW', 'FORCE']) {
      expect(
        answer(_use(_state(id))),
        isA<ChooseOptionAction>().having((a) => a.index, 'index', 0),
        reason: id,
      );
    }
    final last = _state('HEAL');
    final short = _use(
      last.withBoard(
        .p1,
        last.p1.copyWith(deck: last.p1.deck.take(2).toList()),
      ),
    );
    expect(
      answer(short),
      isA<ChooseOptionAction>().having((a) => a.index, 'index', 1),
    );
  });

  test('the question reaches the player over the wire, not its effects', () {
    final asked = _use(_state('ADD'));
    final seen = ProjectedGameState.fromJson(
      jsonDecode(jsonEncode(projectGameState(asked, .p1)))
          as Map<String, Object?>,
    );
    final prompt =
        (seen.pendingPrompt! as VisiblePrompt).prompt as ChooseOptionPrompt;
    expect(prompt.howMany, isTrue);
    expect(prompt.labels, hasLength(3));
    expect(prompt.options, isEmpty);
  });

  test('effects keep "upTo" in their JSON', () {
    for (final effect in _effects.values) {
      final json = {...effect, 'upTo': true};
      final step = EffectStep.fromJson(json) as CountedEffect;
      expect(step.toJson(), containsPair('upTo', true));
      expect(step.exactly(1).toJson(), isNot(contains('upTo')));
      expect(EffectStep.fromJson(effect).toJson(), isNot(contains('upTo')));
    }
  });

  group('a pack is refused if "upTo"', () {
    void refused(List<Map<String, Object?>> effects, String why) => expect(
      () => CardPackManifest.parse(jsonEncode(_pack([_card('BAD', effects)]))),
      throwsA(isA<Object>().having((e) => '$e', 'message', contains(why))),
    );

    test('has nothing to count, or two ways to count', () {
      refused([
        {'kind': 'recoverLife', 'count': 0, 'upTo': true},
      ], 'needs a "count"');
      refused([
        {'kind': 'draw', 'upToHand': 5, 'upTo': true},
      ], 'cannot have "upTo"');
    });

    test('gives Energy to cards of the opponent', () {
      refused([
        {
          'kind': 'attachRestedEnergy',
          'target': {'owner': 'opponent', 'zone': 'leader'},
          'count': 2,
          'upTo': true,
        },
      ], "its player's own cards");
    });

    test('has to be at least one', () {
      for (final minTargets in [1, 2]) {
        refused([
          {
            'kind': 'attachEnergy',
            'target': _mine,
            'count': 2,
            'minTargets': minTargets,
            'upTo': true,
          },
        ], 'cannot have "minTargets"');
      }
    });

    test('leaves open whether the price was paid', () {
      refused([
        {
          'kind': 'mayDo',
          'effects': [
            {
              'kind': 'restEnergyCards',
              'owner': 'self',
              'count': 1,
              'upTo': true,
            },
          ],
          'ifDone': [
            {'kind': 'draw', 'count': 1},
          ],
        },
      ], 'no "upTo"');
    });
  });
}

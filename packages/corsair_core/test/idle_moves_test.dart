import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

/// A red card called [id] that costs 1, with an ability for each of [does].
Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>> does = const [],
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 1,
  'power': 3000,
  if (does.isNotEmpty)
    'abilities': [
      for (final (i, ability) in does.indexed) {'id': 'a$i', ...ability},
    ],
  ...more,
};

const _draw = [
  {'kind': 'draw', 'count': 1},
];
const _own = {'owner': 'self', 'zone': 'character'};
const _returnOne = [
  {'kind': 'returnEnergy', 'amount': 1},
];
const _restOne = [
  {'kind': 'restEnergy', 'amount': 1},
];

Map<String, Object?> _event(String id, Map<String, Object?> does) => _card(
  id,
  does: [
    {'trigger': 'onPlay', ...does},
  ],
  more: {'type': 'event', 'power': null, 'cost': 0},
);

Map<String, Object?> _worker(String id, Map<String, Object?> does) => _card(
  id,
  does: [
    {'trigger': 'activateMain', ...does},
  ],
);

final _pack = CardPackManifest.fromJson({
  'packId': 'test',
  'name': 'Test',
  'version': '1',
  'cards': [
    _card('LEADER', more: {'type': 'leader', 'life': 4, 'power': 5000}),
    _event('PAID', {'costs': _returnOne, 'effects': _draw}),
    _event('STRIKE', {
      'effects': [
        {
          'kind': 'koTarget',
          'target': {'owner': 'opponent', 'zone': 'character'},
        },
      ],
    }),
    _card(
      'READER',
      does: [
        {
          'trigger': 'onEventPlayed',
          'watch': {'owner': 'self', 'zone': 'trash'},
          'effects': _draw,
        },
      ],
    ),
    _worker('GUARD', {
      'costs': _restOne,
      'effects': [
        {
          'kind': 'grantKeyword',
          'target': {..._own, 'onlySelf': true},
          'keyword': 'blocker',
          'duration': 'thisTurn',
        },
      ],
    }),
    _worker('WAKER', {
      'costs': _restOne,
      'effects': [
        {'kind': 'setActive', 'target': _own},
      ],
    }),
    _card(
      'DRUMMER',
      does: [
        {'trigger': 'whenAttacking', 'effects': _draw},
      ],
    ),
    _card(
      'CHARGED',
      does: [
        {'trigger': 'whenAttacking', 'energyRequired': 1, 'effects': _draw},
      ],
    ),
    _card(
      'CONDUCTOR',
      does: [
        {'trigger': 'whenAttacking', 'watch': _own, 'effects': _draw},
      ],
    ),
    _card('PLAIN'),
    _card('GIANT', more: {'power': 9000}),
    for (final (id, power) in [('WALL', 6000), ('FENCE', 5000)])
      _card(
        id,
        more: {
          'power': power,
          'keywords': ['blocker'],
        },
      ),
  ],
});

final _catalog = CardCatalog.fromManifest(_pack);

final _engine = GameEngine(_catalog, writesLog: false);

GameState _state({
  List<String> hand = const [],
  List<String> field = const [],
  List<String> theirs = const [],
  Set<String> rested = const {},
  int energy = 0,
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(
      instanceId: '${seat.name}_leader',
      cardId: 'LEADER',
      rested: rested.contains('${seat.name}_leader'),
    ),
    characters: [
      for (final id in seat == .p1 ? field : theirs)
        CardInstance(instanceId: id, cardId: id, rested: rested.contains(id)),
    ],
    hand: [
      if (seat == .p1)
        for (final id in hand) CardInstance(instanceId: id, cardId: id),
    ],
    activeEnergy: seat == .p1 ? energy : 0,
    restedEnergy: 0,
    energyDeck: 10 - energy,
    deck: [
      for (var i = 0; i < 20; i++)
        CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
    ],
    life: [
      for (var i = 0; i < 3; i++)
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
    sequence: 0,
  );
}

GameState _do(GameState state, GameAction action) =>
    _engine.applyAction(state, .p1, action).valueOrNull!;

/// What is left of the moves of the first player.
List<GameAction> _useful(GameState state) =>
    SoloBot(_catalog).withoutVoid(_engine.legalActions(state, .p1), state, .p1);

bool _plays(GameState state) =>
    _useful(state).any((action) => action is PlayCardAction);
bool _uses(GameState state) =>
    _useful(state).any((action) => action is ActivateAbilityAction);

void main() {
  group('an Event is kept', () {
    test('if its cost cannot be paid', () {
      expect(_plays(_state(hand: ['PAID'])), isFalse);
      expect(_plays(_state(hand: ['PAID'], energy: 1)), isTrue);
    });

    test('if it has no target', () {
      expect(_plays(_state(hand: ['STRIKE'])), isFalse);
      expect(_plays(_state(hand: ['STRIKE'], theirs: ['PLAIN'])), isTrue);
    });

    test('unless a card wants to see one played', () {
      expect(_plays(_state(hand: ['PAID'], field: ['READER'])), isTrue);
    });
  });

  group('an ability is not paid for', () {
    const guard = ActivateAbilityAction(
      sourceInstanceId: 'GUARD',
      abilityId: 'a0',
    );

    test('to give a card what it has', () {
      final state = _state(field: ['GUARD'], energy: 3);
      expect(_uses(state), isTrue);
      final guarded = _do(state, guard);
      expect(
        _engine.legalActions(guarded, .p1).whereType<ActivateAbilityAction>(),
        isNotEmpty,
      );
      expect(_uses(guarded), isFalse);
    });

    test('to make a rested card a Blocker', () {
      expect(
        _uses(_state(field: ['GUARD'], rested: {'GUARD'}, energy: 3)),
        isFalse,
      );
    });

    test('to set cards active that are active', () {
      expect(_uses(_state(field: ['WAKER', 'PLAIN'], energy: 1)), isFalse);
      expect(
        _uses(_state(field: ['WAKER', 'PLAIN'], rested: {'PLAIN'}, energy: 1)),
        isTrue,
      );
    });
  });

  test('a rested card is set active, not an active one', () {
    final asked = _do(
      _state(field: ['WAKER', 'GIANT', 'PLAIN'], rested: {'PLAIN'}, energy: 1),
      const ActivateAbilityAction(sourceInstanceId: 'WAKER', abilityId: 'a0'),
    );
    expect(
      {
        for (final action in _useful(asked))
          if (action is SelectTargetsAction) ...action.targetInstanceIds,
      },
      {'PLAIN'},
    );
  });

  group('an attack that cannot hit', () {
    Set<String> attackers(GameState state) => {
      for (final action in _useful(state))
        if (action is DeclareAttackAction) action.attackerInstanceId,
    };

    test('is not made', () {
      expect(attackers(_state(field: ['PLAIN', 'GIANT'])), {
        'p1_leader',
        'GIANT',
      });
    });

    test('is made for an ability', () {
      expect(attackers(_state(field: ['DRUMMER'])), contains('DRUMMER'));
    });

    test('is not made for the ability of another card', () {
      final state = _state(field: ['DRUMMER', 'PLAIN', 'CHARGED']);
      expect(attackers(state), {'p1_leader', 'DRUMMER'});
    });

    test('is made for an ability about the attacks of others', () {
      expect(
        attackers(_state(field: ['CONDUCTOR', 'PLAIN'])),
        containsAll(['CONDUCTOR', 'PLAIN']),
      );
    });

    test('is not made by the easiest bot, whatever its luck', () {
      for (var seed = 0; seed < 30; seed++) {
        final state = _state(
          field: ['PLAIN'],
          rested: {'p1_leader'},
        ).copyWith(rngState: seed);
        expect(
          SoloBot(_catalog, difficulty: .novice).chooseAction(state, .p1),
          isNot(isA<DeclareAttackAction>()),
        );
      }
    });
  });

  test('the last attacker gets the Energy that nothing else needs', () {
    List<GameAction> left(GameState state) =>
        SoloBot(_catalog)
            .withoutWaste(_engine.legalActions(state, .p1), state, .p1);
    bool attacks(GameState state) =>
        left(state).any((action) => action is DeclareAttackAction);

    final spare = _state(energy: 1);
    expect(attacks(spare), isFalse);
    const attach = AttachEnergyAction(targetInstanceId: 'p1_leader');
    expect(
      left(spare).whereType<AttachEnergyAction>().single.targetInstanceId,
      attach.targetInstanceId,
    );
    expect(attacks(_do(spare, attach)), isTrue);
    expect(attacks(_state(hand: ['PLAIN'], energy: 1)), isTrue);
  });

  test('something is left if a tie does not hit', () {
    final rules = GameRules.builtIn.toJson();
    final catalog = CardCatalog.fromManifest(
      _pack,
      rules: GameRules.fromJson({
        ...rules,
        'combat': {...rules['combat']! as Map<String, Object?>}
          ..remove('tieHits'),
      }),
    );
    expect(catalog.rules.tieHits, isFalse);
    final state = _state();
    final legal = GameEngine(catalog).legalActions(state, .p1);
    expect(legal.whereType<DeclareAttackAction>(), isNotEmpty);
    expect(
      SoloBot(catalog, difficulty: .tactical).chooseAction(state, .p1),
      isA<EndMainPhaseAction>(),
    );
  });

  group('the last attack', () {
    List<GameAction> blocks(
      List<String> theirs, {
      List<String> field = const [],
    }) {
      final state = _do(
        _state(field: field, theirs: theirs),
        const DeclareAttackAction(
          attackerInstanceId: 'p1_leader',
          targetInstanceId: 'p2_leader',
        ),
      );
      return SoloBot(_catalog)
          .withoutWaste(_engine.legalActions(state, .p2), state, .p2);
    }

    Set<String?> blockers(List<GameAction> actions) => {
      for (final action in actions)
        if (action is DeclareBlockerAction) action.blockerInstanceId,
    };

    test('is blocked by a stronger Blocker, which costs nothing', () {
      expect(blockers(blocks(['WALL', 'FENCE'])), {'WALL'});
    });

    test('may hit if the Blocker would fall', () {
      expect(blockers(blocks(['FENCE'])), {'FENCE', null});
    });

    test('is not this one, so the Blocker may wait', () {
      expect(blockers(blocks(['WALL'], field: ['GIANT'])), {'WALL', null});
    });
  });
}

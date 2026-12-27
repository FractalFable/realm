import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

/// A Character called [id] with [keywords], and with [effects] of [trigger].
Map<String, Object?> _card(
  String id, {
  String type = 'character',
  int cost = 2,
  int power = 4000,
  List<String> keywords = const [],
  String trigger = 'activateMain',
  List<Map<String, Object?>> costs = const [],
  List<Map<String, Object?>> effects = const [],
}) => {
  'id': id,
  'name': id,
  'type': type,
  'colors': ['red'],
  if (type == 'leader') 'life': 4 else 'cost': cost,
  'power': power,
  'keywords': keywords,
  if (effects.isNotEmpty)
    'abilities': [
      {'id': 'a', 'trigger': trigger, 'costs': costs, 'effects': effects},
    ],
};

Map<String, Object?> _on(
  String kind, {
  String owner = 'opponent',
  Map<String, Object?> more = const {},
}) => {
  'kind': kind,
  'target': {'owner': owner, 'zone': 'character'},
  ...more,
};

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', type: 'leader', power: 5000),
      _card('PLAIN'),
      _card('GUARD', keywords: ['blocker']),
      _card('HASTY', keywords: ['rushCharacters']),
      _card('HUNTER', keywords: ['attacksActive']),
      _card('ROCK', keywords: ['battleProof']),
      _card('ANCHOR', keywords: ['effectProof']),
      _card(
        'DRAWER',
        effects: [
          {'kind': 'draw', 'count': 1},
        ],
      ),
      _card(
        'SMASHER',
        costs: [
          {'kind': 'restSelf'},
        ],
        effects: [_on('koTarget')],
      ),
      _card('LIFTER', effects: [_on('bounceToHand')]),
      _card(
        'PUSHER',
        costs: [
          {'kind': 'restSelf'},
        ],
        effects: [_on('restTarget')],
      ),
      _card(
        'TIRED',
        costs: [
          {'kind': 'restSelf'},
        ],
        effects: [
          {'kind': 'draw', 'count': 1},
        ],
      ),
      _card(
        'LAST',
        trigger: 'onKO',
        effects: [
          {'kind': 'draw', 'count': 1},
        ],
      ),
      _card(
        'BANNER',
        trigger: 'continuous',
        effects: [
          _on('modifyPower', owner: 'self', more: {'delta': 1000}),
        ],
      ),
      _card(
        'MUTER',
        trigger: 'endOfTurn',
        effects: [
          _on(
            'grantKeyword',
            owner: 'self',
            more: {
              'keyword': 'silenced',
              'duration': 'thisTurn',
              'allTargets': true,
            },
          ),
        ],
      ),
      _card(
        'DREAMER',
        trigger: 'endOfTurn',
        effects: [
          {'kind': 'draw', 'count': 1},
        ],
      ),
      _card(
        'HUSH',
        trigger: 'continuous',
        effects: [
          _on('grantKeyword', more: {'keyword': 'silenced'}),
        ],
      ),
    ],
  }),
);
final _engine = GameEngine(_catalog);

CardInstance _one(String id, {bool rested = false, int turnPlayed = 1}) =>
    CardInstance(
      instanceId: id.toLowerCase(),
      cardId: id,
      rested: rested,
      turnPlayed: turnPlayed,
    );

GameState _state({
  List<CardInstance> own = const [],
  List<CardInstance> theirs = const [],
  List<CardInstance> hand = const [],
  Map<String, CardKeyword> given = const {},
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
    characters: seat == .p1 ? own : theirs,
    hand: seat == .p1 ? hand : const [],
    activeEnergy: 5,
    restedEnergy: 0,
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
    keywordModifiers: [
      for (final MapEntry(key: id, value: keyword) in given.entries)
        KeywordModifier(
          targetInstanceId: id,
          keyword: keyword,
          duration: .thisTurn,
          sourceSeat: .p1,
        ),
    ],
  );
}

GameState _do(GameState state, PlayerSeat seat, GameAction action) {
  final result = _engine.applyAction(state, seat, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

RuleErrorCode? _refusal(GameState state, PlayerSeat seat, GameAction action) =>
    _engine.applyAction(state, seat, action).errorOrNull?.code;

DeclareAttackAction _attack(String attacker, String target) =>
    DeclareAttackAction(attackerInstanceId: attacker, targetInstanceId: target);

/// What [attacker] can attack, as the engine lists it. The engine has to
/// refuse the rest.
Set<String> _targetsOf(GameState state, String attacker) {
  final all = ['p2_leader', for (final c in state.p2.characters) c.instanceId];
  final legal = {
    for (final action in _engine.legalActions(state, .p1))
      if (action is DeclareAttackAction &&
          action.attackerInstanceId == attacker)
        action.targetInstanceId,
  };
  for (final target in all) {
    expect(
      _refusal(state, .p1, _attack(attacker, target)) == null,
      legal.contains(target),
      reason: target,
    );
  }
  return legal;
}

GameState _use(GameState state, String id) => _do(
  state,
  .p1,
  ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'),
);

/// The cards that the player can choose from now.
List<String> _choices(GameState state) => switch (state.pendingPrompt) {
  SelectTargetsPrompt(:final candidateInstanceIds) => candidateInstanceIds,
  _ => const [],
};

void main() {
  final theirs = [_one('PLAIN'), _one('GUARD', rested: true)];

  test('a card that cannot attack, or cannot be rested, does not', () {
    for (final keyword in [
      CardKeyword.cannotAttack,
      CardKeyword.cannotBeRested,
    ]) {
      final state = _state(
        own: [_one('HUNTER')],
        theirs: theirs,
        given: {'hunter': keyword, 'p1_leader': keyword},
      );
      expect(_targetsOf(state, 'hunter'), isEmpty);
      expect(_targetsOf(state, 'p1_leader'), isEmpty);
    }
  });

  test('some attack active Characters, or only Characters at first', () {
    expect(_targetsOf(_state(own: [_one('PLAIN')], theirs: theirs), 'plain'), {
      'p2_leader',
      'guard',
    });
    expect(
      _targetsOf(_state(own: [_one('HUNTER')], theirs: theirs), 'hunter'),
      {'p2_leader', 'plain', 'guard'},
    );
    final hasty = [_one('HASTY', turnPlayed: 5)];
    expect(_targetsOf(_state(own: hasty, theirs: theirs), 'hasty'), {'guard'});
    expect(_targetsOf(_state(own: hasty), 'hasty'), isEmpty);
    expect(
      _targetsOf(
        _state(own: hasty, theirs: theirs, given: {'hasty': .rush}),
        'hasty',
      ),
      {'p2_leader', 'guard'},
    );
    expect(_targetsOf(_state(own: [_one('HASTY')], theirs: theirs), 'hasty'), {
      'p2_leader',
      'guard',
    });
  });

  test('a Blocker that cannot block is not asked', () {
    GameState attacked(Map<String, CardKeyword> given) => _do(
      _state(own: [_one('PLAIN')], theirs: [_one('GUARD')], given: given),
      .p1,
      _attack('p1_leader', 'p2_leader'),
    );
    expect(attacked(const {}).battle!.step, BattleStep.block);
    for (final keyword in [
      CardKeyword.cannotBlock,
      CardKeyword.cannotBeRested,
      CardKeyword.silenced,
    ]) {
      expect(attacked({'guard': keyword}).battle!.step, BattleStep.counter);
    }
  });

  test('battle-proof cards fall by effects, but not in battle', () {
    final state = _state(
      own: [_one('SMASHER')],
      theirs: [_one('ROCK', rested: true)],
    );
    final fought = _do(
      _do(state, .p1, _attack('p1_leader', 'rock')),
      .p2,
      const PassCounterStepAction(),
    );
    expect(fought.battle, isNull);
    expect(fought.p2.characters, hasLength(1));
    // The built-in rules take the only target there is.
    final hit = _use(state, 'smasher');
    expect(hit.p2.characters, isEmpty);
  });

  test('effect-proof cards stay in play, whatever the opponent does', () {
    for (final id in ['SMASHER', 'LIFTER']) {
      final state = _use(
        _state(
          own: [_one(id)],
          theirs: [_one('ANCHOR'), _one('PLAIN'), _one('GUARD')],
        ),
        id.toLowerCase(),
      );
      expect(_choices(state), ['plain', 'guard'], reason: id);
    }
    // They can still be rested.
    final state = _state(own: [_one('PUSHER')], theirs: [_one('ANCHOR')]);
    expect(_use(state, 'pusher').p2.characters.single.rested, isTrue);
  });

  test('what cannot be rested is no target for that, and pays no cost', () {
    final state = _state(
      own: [_one('PUSHER'), _one('TIRED')],
      theirs: [_one('PLAIN'), _one('GUARD'), _one('ROCK')],
      given: {'plain': .cannotBeRested, 'tired': .cannotBeRested},
    );
    expect(_choices(_use(state, 'pusher')), ['guard', 'rock']);
    expect(
      _refusal(
        state,
        .p1,
        const ActivateAbilityAction(sourceInstanceId: 'tired', abilityId: 'a'),
      ),
      RuleErrorCode.abilityUnavailable,
    );
  });

  test('a card that stays rested does so in the next refresh only', () {
    GameState endTurn(GameState state) =>
        _do(state, state.activePlayer, const EndMainPhaseAction());
    // Of either player, though the effect came in the turn of the first.
    var state = _state(
      own: [_one('PLAIN', rested: true)],
      theirs: [_one('GUARD', rested: true), _one('ROCK', rested: true)],
      given: {'plain': .staysRested, 'guard': .staysRested},
    );
    state = endTurn(state);
    expect([for (final c in state.p2.characters) c.rested], [true, false]);
    state = endTurn(state);
    expect(state.p1.characters.single.rested, isTrue);
    expect(state.keywordModifiers, isEmpty);
    state = endTurn(endTurn(state));
    expect(state.p1.characters.single.rested, isFalse);
    expect(state.p2.characters.first.rested, isFalse);
  });

  group('a silenced card', () {
    test('has no printed abilities and keywords, but keeps given ones', () {
      final state = _state(
        own: [_one('DRAWER'), _one('BANNER')],
        given: {'drawer': .silenced, 'banner': .silenced},
      );
      expect(
        _engine.legalActions(state, .p1).whereType<ActivateAbilityAction>(),
        isEmpty,
      );
      final drawer = state.p1.characters.first;
      expect(state.effectivePower(.p1, drawer, _catalog), 4000);

      final guarded = _state(
        theirs: [_one('GUARD'), _one('PLAIN')],
        given: {'guard': .silenced},
      );
      final [guard, plain] = guarded.p2.characters;
      expect(guarded.hasKeyword(guard, .blocker, _catalog), isFalse);
      final given = guarded.copyWith(
        keywordModifiers: [
          ...guarded.keywordModifiers,
          const KeywordModifier(
            targetInstanceId: 'guard',
            keyword: .blocker,
            duration: .thisTurn,
            sourceSeat: .p2,
          ),
        ],
      );
      expect(given.hasKeyword(guard, .blocker, _catalog), isTrue);
      expect(given.hasKeyword(plain, .blocker, _catalog), isFalse);
    });

    test('does nothing when it falls', () {
      GameState after(Map<String, CardKeyword> given) => _use(
        _state(own: [_one('SMASHER')], theirs: [_one('LAST')], given: given),
        'smasher',
      );
      expect(after(const {}).p2.hand, hasLength(1));
      expect(after({'last': .silenced}).p2.hand, isEmpty);
    });

    test('does not even do what was already waiting', () {
      int drawn(List<String> own) => _do(
        _state(own: [for (final id in own) _one(id)]),
        .p1,
        const EndMainPhaseAction(),
      ).p1.hand.length;
      expect(drawn(['DREAMER', 'MUTER']), 1);
      expect(drawn(['MUTER', 'DREAMER']), 0);
    });

    test('can be so for as long as another card is in play', () {
      final state = _state(
        own: [_one('BANNER'), _one('PLAIN')],
        theirs: [_one('HUSH')],
      );
      int power(GameState state) =>
          state.effectivePower(.p1, state.p1.characters.last, _catalog);
      expect(power(state), 4000);
      expect(
        power(state.withBoard(.p2, state.p2.copyWith(characters: []))),
        5000,
      );
      // Two of them silence each other, and the others too.
      final both = _state(
        own: [_one('HUSH'), _one('BANNER'), _one('PLAIN')],
        theirs: [
          CardInstance(instanceId: 'hush2', cardId: 'HUSH'),
          _one('GUARD'),
        ],
      );
      expect(power(both), 4000);
      expect(both.canBlock(both.p2.characters.last, _catalog), isFalse);
    });

    test('is a new card once it is played again', () {
      final state = _do(
        _state(hand: [_one('GUARD')], given: {'guard': .silenced}),
        .p1,
        const PlayCardAction(handInstanceId: 'guard'),
      );
      expect(
        state.hasKeyword(state.p1.characters.single, .blocker, _catalog),
        isTrue,
      );
    });
  });

  group('filters', () {
    final state = _state(
      own: [_one('PLAIN'), _one('GUARD', rested: true), _one('ROCK')],
    );
    List<String> find(Map<String, Object?> more) {
      final filter = TargetFilter.fromJson({
        'owner': 'self',
        'zone': 'character',
        ...more,
      });
      final again = TargetFilter.fromJson(
        jsonDecode(jsonEncode(filter.toJson())) as Map<String, Object?>,
      );
      expect(again.toJson(), filter.toJson());
      return state.findTargets(.p1, again, _catalog, sourceInstanceId: 'plain');
    }

    test('take one of several descriptions', () {
      expect(
        find({
          'anyOf': [
            {'mustBeRested': true},
            {
              'names': ['ROCK'],
            },
          ],
        }),
        ['guard', 'rock'],
      );
      expect(
        find({
          'mustBeActive': true,
          'anyOf': [
            {'mustBeRested': true},
            {
              'names': ['ROCK'],
            },
          ],
        }),
        ['rock'],
      );
      expect(
        () => find({
          'anyOf': [
            {'zone': 'hand'},
          ],
        }),
        throwsArgumentError,
      );
    });

    test('compare the cost with a number of the match', () {
      Map<String, Object?> cheap(String of, String owner) => {
        'maxCostOf': {'of': of, 'owner': owner},
      };
      expect(find(cheap('life', 'self')), hasLength(3));
      expect(find(cheap('characters', 'opponent')), isEmpty);
      expect(find(cheap('characters', 'any')), hasLength(3));
    });
  });

  test('the bot uses hindering keywords on the other side', () {
    final catalog = CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        'packId': 'test',
        'name': 'Test',
        'version': '1',
        'cards': [
          _card('LEAD', type: 'leader'),
          _card('PLAIN'),
          _card('BIG', cost: 7, power: 9000),
          _card(
            'BINDER',
            effects: [
              {
                'kind': 'grantKeyword',
                'target': {'owner': 'any', 'zone': 'character'},
                'keyword': 'staysRested',
                'duration': 'thisTurn',
              },
            ],
          ),
        ],
      }),
    );
    final state = GameEngine(catalog)
        .applyAction(
          _state(
            own: [_one('BINDER', rested: true)],
            theirs: [_one('BIG'), _one('PLAIN', rested: true)],
          ),
          .p1,
          const ActivateAbilityAction(
            sourceInstanceId: 'binder',
            abilityId: 'a',
          ),
        )
        .valueOrNull!;
    for (final difficulty in BotDifficulty.values) {
      final action = SoloBot(
        catalog,
        difficulty: difficulty,
      ).chooseAction(state, .p1);
      expect((action as SelectTargetsAction).targetInstanceIds, [
        'plain',
      ], reason: '$difficulty');
    }
  });

  test('the bot does not waste an ability on cards that resist it', () {
    /// Whether it uses the ability of [id] in its turn.
    bool uses(String id, String target) {
      final bot = SoloBot(_catalog);
      var state = _state(
        own: [_one(id)],
        theirs: [_one(target)],
        given: {'rock': .cannotBeRested},
      );
      while (state.turnNumber == 5 && !state.isGameOver) {
        final seat =
            state.pendingPrompt?.player ??
            state.battle?.defenderSeat ??
            state.activePlayer;
        final action = bot.chooseAction(state, seat);
        if (action is ActivateAbilityAction) {
          return true;
        }
        state = _do(state, seat, action);
      }
      return false;
    }

    expect(uses('SMASHER', 'PLAIN'), isTrue);
    expect(uses('SMASHER', 'ANCHOR'), isFalse);
    expect(uses('PUSHER', 'PLAIN'), isTrue);
    expect(uses('PUSHER', 'ROCK'), isFalse);
  });
}

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

Map<String, Object?> _grant(
  String keyword,
  Map<String, Object?> target, [
  Map<String, Object?> more = const {},
]) => {
  'kind': 'grantKeyword',
  'target': target,
  'keyword': keyword,
  'minTargets': 1,
  'duration': 'thisTurn',
  ...more,
};

/// A Leader with a [keyword] that is always on.
Map<String, Object?> _leader(
  String id,
  String keyword, [
  Map<String, Object?> ability = const {},
]) => card(
  id,
  effects: [
    {'kind': 'grantKeyword', 'target': at('leader'), 'keyword': keyword},
  ],
  ability: {'trigger': 'continuous', ...ability},
  more: {'type': 'leader', 'life': 4, 'cost': null},
);

const _event = {'type': 'event', 'power': null};
const _untilTheirTurnEnds = {'duration': 'untilEndOfOpponentTurn'};

final _match = SmallMatch([
  card('BIG', more: {'cost': 4, 'power': 7000}),
  card(
    'HERO',
    effects: drawOne,
    ability: {'trigger': 'onPlay'},
    more: {
      'keywords': ['rush'],
    },
  ),
  card(
    'SCRAP',
    effects: drawOne,
    ability: {'trigger': 'onKO'},
    more: {'cost': 1, 'power': 2000},
  ),
  card('CHEER', effects: drawOne, ability: {'trigger': 'onPlay'}, more: _event),
  card(
    'ECHO',
    effects: [
      {'kind': 'useAbility', 'trigger': 'onPlay'},
    ],
    ability: {'trigger': 'lifeTrigger'},
    more: {
      'abilities': [
        {'id': 'p', 'trigger': 'onPlay', 'effects': drawOne},
        {
          'id': 'l',
          'trigger': 'lifeTrigger',
          'effects': [
            {'kind': 'useAbility', 'trigger': 'onPlay'},
          ],
        },
      ],
    },
  ),
  card(
    'BROKER',
    effects: [
      _grant('cheaperNextPlay', at('leader'), {
        'count': 2,
        'against': at('hand', 'self', {'minCost': 4}),
      }),
    ],
  ),
  card(
    'SHY',
    effects: [
      {
        'kind': 'grantKeyword',
        'target': at('hand', 'self', {'onlySelf': true}),
        'keyword': 'notPlayedByEffects',
      },
    ],
    ability: {'trigger': 'continuous'},
  ),
  card(
    'USHER',
    effects: [
      {
        'kind': 'playCard',
        'target': at('hand', 'self', {
          'cardTypes': ['character'],
          'maxCost': 3,
        }),
      },
    ],
  ),
  card(
    'DIGGER',
    effects: [
      {'kind': 'playFromTrash', 'maxCost': 3},
    ],
  ),
  card(
    'HUSH',
    effects: [
      _grant('noOnPlay', at('leader', 'opponent'), _untilTheirTurnEnds),
    ],
    ability: {
      'costs': [
        {'kind': 'trashFromHand', 'count': 1},
      ],
    },
  ),
  card(
    'TOLL',
    effects: [
      _grant('paysToAttack', at('character', 'opponent'), {
        'count': 2,
        'allTargets': true,
        ..._untilTheirTurnEnds,
      }),
    ],
  ),
  card(
    'FROST',
    effects: [
      _grant('energyStaysRested', at('leader', 'opponent'), {
        'count': 1,
        ..._untilTheirTurnEnds,
      }),
    ],
  ),
  card(
    'CAPTAIN',
    effects: const [],
    ability: {
      'id': 'given',
      'trigger': 'insteadOfKo',
      'watch': at('character'),
      'by': 'battle',
      'optional': true,
      'costs': [
        {'kind': 'trashFromHand', 'count': 1},
      ],
    },
    more: {'type': 'leader', 'life': 4, 'cost': null},
  ),
  card(
    'ICE',
    effects: [
      {
        'kind': 'grantKeyword',
        'target': at('field', 'opponent', {'mustBeRested': true}),
        'keyword': 'staysRested',
        'orEnergy': true,
        'maxTargets': 2,
        'duration': 'untilEndOfOpponentTurn',
      },
    ],
  ),
  card(
    'SHELTER',
    effects: [
      _grant('givenAbility', at('leader'), {
        'ability': {
          'id': 'given',
          'trigger': 'insteadOfKo',
          'watch': at('character'),
          'by': 'battle',
          'optional': true,
          'costs': [
            {'kind': 'trashFromHand', 'count': 1},
          ],
          'effects': <Object?>[],
        },
      }),
    ],
    ability: {'trigger': 'counter'},
    more: {..._event, 'cost': 1},
  ),
  _leader('TIRED', 'playsRested'),
  _leader('MUTE', 'noOnPlay'),
  _leader('KEEPER', 'takesNewEnergy', {
    'conditions': [
      {'kind': 'count', 'of': 'energy', 'min': 1},
    ],
  }),
]);

final _bot = SoloBot(_match.catalog);

int _energyOf(PlayerBoardState board) => board.totalEnergy;

void main() {
  group('the next card that fits is cheaper', () {
    late final state = _match.use(
      _match.state(mine: ['BROKER'], hand: ['BIG', 'PLAIN', 'BIG']),
      'broker',
    );
    int price(GameState state, String id) => state.playCost(
      .p1,
      state.p1.hand.firstWhere((c) => c.instanceId == id),
      _match.catalog,
    );

    test('and only that one, once', () {
      // There are 3 active Energy, too few for its 4.
      expect(price(state, 'h_big'), 2);
      expect(price(state, 'h_plain'), 3);
      final next = _match.play(state, 'big');
      expect(next.p1.activeEnergy, 1);
      expect(price(next, 'h_big2'), 4);
      expect(next.keywordModifiers, isEmpty);
    });

    test('while its cost is the same for effects', () {
      expect(state.effectiveCost(state.p1.hand.first, _match.catalog), 4);
    });

    test('until the turn is over, and another card does not use it up', () {
      final other = _match.play(state, 'plain');
      expect(price(other, 'h_big'), 2);
      expect(price(_match.endTurn(state), 'h_big'), 4);
    });

    test('also for who looks at the table', () {
      final view = ProjectedGameState.fromJson(
        projectGameState(state, .p1).toJson(),
      );
      expect(view.playCost(.p1, state.p1.hand.first, _match.catalog), 2);
    });

    test('and the bot asks for it only with such a card', () {
      GameAction of(List<String> hand) =>
          _bot.chooseAction(_match.state(mine: ['BROKER'], hand: hand), .p1);
      expect(of(['BIG']), isA<ActivateAbilityAction>());
      expect(of(['CHEER']), isNot(isA<ActivateAbilityAction>()));
    });
  });

  group('Characters arrive rested', () {
    test('from the hand, by effects, and from the trash', () {
      final state = _match.state(
        leader: 'TIRED',
        mine: ['USHER', 'DIGGER'],
        hand: ['HERO', 'PLAIN'],
        trash: ['SCRAP'],
      );
      final played = _match.play(state, 'hero');
      expect(played.p1.characters.last.rested, isTrue);
      expect(
        _match.engine
            .legalActions(played, .p1)
            .whereType<DeclareAttackAction>()
            .any((a) => a.attackerInstanceId == 'h_hero'),
        isFalse,
      );
      var next = _match.choose(_match.use(state, 'usher'), ['h_plain']);
      expect(next.p1.characters.last.rested, isTrue);
      next = _match.use(state, 'digger');
      if (next.pendingPrompt != null) {
        next = _match.choose(next, ['t_scrap']);
      }
      expect(next.p1.characters.last.instanceId, 't_scrap');
      expect(next.p1.characters.last.rested, isTrue);
    });
  });

  group('without what happens when a card is played', () {
    test('Characters do nothing, but Events do', () {
      final state = _match.state(leader: 'MUTE', hand: ['HERO', 'CHEER']);
      expect(_match.play(state, 'hero').p1.hand, hasLength(1));
      expect(_match.play(state, 'cheer').p1.hand, hasLength(2));
      final other = _match.state(hand: ['HERO', 'CHEER']);
      expect(_match.play(other, 'hero').p1.hand, hasLength(2));
    });

    test('a life trigger that would do the same does nothing, too', () {
      GameState hit(String theirLeader) {
        final next = _match.letThrough(
          _match.attack(
            _match.state(theirLeader: theirLeader, theirLife: ['ECHO']),
            'p1_leader',
            'p2_leader',
          ),
        );
        return _match.act(
          next,
          const ResolveLifeTriggerAction(activateTrigger: true),
        );
      }

      expect(hit('LEAD').p2.hand, hasLength(1));
      expect(hit('MUTE').p2.hand, isEmpty);
    });

    test('the opponent is without it until their turn ends', () {
      var next = _match.use(
        _match.state(mine: ['HUSH'], hand: ['PLAIN'], theirHand: ['HERO']),
        'hush',
      );
      next = _match.endTurn(next);
      final hand = next.p2.hand.length;
      next = _match.play(next, 'hero');
      expect(next.p2.hand, hasLength(hand - 1));
      next = _match.endTurn(next);
      expect(next.leaderHas(.p2, .noOnPlay, _match.catalog), isFalse);
    });

    test('and the bot pays for that once', () {
      final state = _match.state(
        mine: ['HUSH'],
        hand: ['BIG', 'BIG', 'BIG', 'BIG', 'BIG', 'BIG'],
        theirHand: ['HERO'],
      );
      bool uses(GameState state) => _bot
          .withoutWaste(_match.engine.legalActions(state, .p1), state, .p1)
          .any((a) => a is ActivateAbilityAction);
      expect(uses(state), isTrue);
      final next = _match.choose(_match.use(state, 'hush'), ['h_big']);
      expect(uses(next), isFalse);
    });
  });

  group('one new Energy goes to the Leader', () {
    GameState after({required int energy}) {
      final state = _match.state(theirLeader: 'KEEPER');
      return _match.endTurn(
        state.withBoard(
          .p2,
          state.p2.copyWith(
            activeEnergy: energy,
            restedEnergy: 0,
            energyDeck: 10 - energy,
          ),
        ),
      );
    }

    test('if there was some before', () {
      final next = after(energy: 3);
      expect(next.p2.leader.attachedEnergy, 1);
      expect(next.p2.activeEnergy, 4);
      expect(_energyOf(next.p2), 10);
    });

    test('and none otherwise', () {
      final next = after(energy: 0);
      expect(next.p2.leader.attachedEnergy, 0);
      expect(next.p2.activeEnergy, 2);
    });

    test('and none if there is no more', () {
      expect(after(energy: 10).p2.leader.attachedEnergy, 0);
    });
  });

  test('no effect plays a card that forbids it, but its player can', () {
    final state = _match.state(
      mine: ['USHER', 'DIGGER'],
      hand: ['SHY', 'PLAIN'],
      trash: ['SHY'],
    );
    // The other one is not even a choice.
    expect(_match.use(state, 'usher').p1.characters.last.instanceId, 'h_plain');
    expect(_match.play(state, 'shy').p1.characters.last.instanceId, 'h_shy');
    // Only the hand is meant.
    var next = _match.use(state, 'digger');
    if (next.pendingPrompt != null) next = _match.choose(next, ['t_shy']);
    expect(next.p1.characters.last.instanceId, 't_shy');
  });

  group('an attack costs cards', () {
    GameState theirTurn(List<String> hand) => _match.endTurn(
      _match.use(
        _match.state(mine: ['TOLL'], theirs: ['BIG'], theirHand: hand),
        'toll',
      ),
    );

    test('which are trashed first', () {
      final state = theirTurn(['PLAIN', 'HERO']);
      // They have drawn one more.
      expect(state.p2.hand, hasLength(3));
      final attacked = _match.attack(state, 'big', 'p1_leader');
      expect(attacked.battle, isNotNull);
      final next = _match.choose(attacked, ['h_plain', 'h_hero']);
      expect(next.p2.hand, hasLength(1));
      expect(_match.letThrough(next).p1.life, hasLength(3));
    });

    test('and without them there is none', () {
      final state = theirTurn(const []);
      expect(state.p2.hand, hasLength(1));
      expect(
        state.canAttack(state.p2.characters.single, _match.catalog),
        isFalse,
      );
      expect(state.canAttack(state.p2.leader, _match.catalog), isTrue);
      final view = ProjectedGameState.fromJson(
        projectGameState(state, .p1).toJson(),
      );
      expect(
        view.canAttack(view.p2.characters.single, _match.catalog),
        isFalse,
      );
    });

    test('and the bot keeps its cards', () {
      final state = _match.rested(theirTurn(['PLAIN', 'HERO']), 'p2_leader');
      expect(_bot.chooseAction(state, .p2), isNot(isA<DeclareAttackAction>()));
    });

    test('until their turn is over', () {
      final next = _match.endTurn(_match.endTurn(theirTurn(const [])));
      expect(next.activePlayer, PlayerSeat.p2);
      expect(next.attackPrice(next.p2.characters.single), 0);
    });
  });

  group('rested Energy stays so', () {
    test('for one refresh', () {
      var next = _match.use(_match.state(mine: ['FROST']), 'frost');
      next = _match.endTurn(next);
      expect(next.p2.restedEnergy, 1);
      expect(next.p2.activeEnergy, 6);
      expect(next.log.map((e) => e.message).join(), contains('stayed rested'));
      next = _match.endTurn(_match.endTurn(next));
      expect(next.p2.restedEnergy, 0);
    });

    test('but not more than was rested then', () {
      final state = _match.state(mine: ['FROST']);
      final next = _match.use(
        state.withBoard(
          .p2,
          state.p2.copyWith(activeEnergy: 5, restedEnergy: 0),
        ),
        'frost',
      );
      expect(next.keywordModifiers, isEmpty);
    });

    test('together with cards, as the player likes', () {
      final state = _match.rested(
        _match.state(mine: ['ICE'], theirs: ['BIG', 'PLAIN']),
        'big',
      );
      final asked = _match.use(state, 'ice');
      expect((asked.pendingPrompt! as ChooseOptionPrompt).labels, [
        'No Energy',
        '1 Energy',
        '2 Energy',
      ]);
      final mixed = _match.endTurn(_match.option(asked, 1));
      expect(mixed.p2.restedEnergy, 1);
      expect(mixed.findInPlay('big')!.$2.rested, isTrue);
      final energy = _match.endTurn(_match.option(asked, 2));
      expect(energy.p2.restedEnergy, 2);
      expect(energy.findInPlay('big')!.$2.rested, isFalse);
    });

    test('and the bot keeps the most of the opponent', () {
      GameState played(GameState state) {
        final action = _bot.chooseAction(state, .p1);
        expect(action, isA<ActivateAbilityAction>());
        final asked = _match.act(state, action);
        return _match.act(asked, _bot.chooseAction(asked, .p1));
      }

      final state = _match.state(mine: ['ICE'], theirs: ['BIG', 'PLAIN']);
      expect(played(state).energyKeptRested(.p2), 2);
      expect(played(_match.rested(state, 'big')).energyKeptRested(.p2), 1);
    });
  });

  group('a Leader with one more ability', () {
    GameState attacked({
      List<String> hand = const ['SHELTER', 'PLAIN'],
      String leader = 'LEAD',
    }) => _match.attack(
      _match.rested(
        _match.state(
          mine: ['BIG'],
          theirs: ['SCRAP'],
          theirHand: hand,
          theirLeader: leader,
        ),
        'scrap',
      ),
      'big',
      'scrap',
    );
    GameState countered(GameState state) => _match.act(
      state,
      const PlayCounterCardAction(handInstanceId: 'h_shelter'),
    );

    test('can save a Character for a card', () {
      final asked = _match.letThrough(countered(attacked()));
      final prompt = asked.pendingPrompt! as ConfirmAbilityPrompt;
      // The Event says what it does, not the Leader.
      expect(prompt.trigger.sourceCardId, 'SHELTER');
      final next = _match.answer(asked, yes: true);
      expect(next.findInPlay('scrap'), isNotNull);
      expect(next.p2.hand, isEmpty);
      expect(next.battle, isNull);
      expect(_match.answer(asked, yes: false).findInPlay('scrap'), isNull);
      expect(_match.endTurn(next).keywordModifiers, isEmpty);
    });

    test('has it beside its own with the same name', () {
      var next = _match.letThrough(countered(attacked(leader: 'CAPTAIN')));
      final from = <String>[];
      for (
        var prompt = next.pendingPrompt;
        prompt is ConfirmAbilityPrompt;
        prompt = next.pendingPrompt
      ) {
        from.add(prompt.trigger.sourceCardId);
        next = _match.answer(next, yes: false);
      }
      expect(from, ['CAPTAIN', 'SHELTER']);
      expect(next.findInPlay('scrap'), isNull);
    });

    test('is not asked without a card to pay with', () {
      final next = _match.letThrough(countered(attacked(hand: ['SHELTER'])));
      expect(next.findInPlay('scrap'), isNull);
    });

    test('stays so in a saved match', () {
      final state = countered(attacked());
      final read = KeywordModifier.fromJson(
        state.keywordModifiers.single.toJson(),
      );
      expect(read.toJson(), state.keywordModifiers.single.toJson());
      expect(read.ability?.trigger, AbilityTrigger.insteadOfKo);
      expect(read.abilityCardId, 'SHELTER');
    });

    test('is what the bot wants for a good Character only', () {
      GameState attack(String target) => _match.attack(
        _match.rested(
          _match.state(
            mine: ['BIG'],
            theirs: [target],
            theirHand: ['SHELTER', 'CHEER'],
          ),
          target.toLowerCase(),
        ),
        'big',
        target.toLowerCase(),
      );
      expect(
        _bot.chooseAction(attack('PLAIN'), .p2),
        isA<PlayCounterCardAction>(),
      );
      expect(
        _bot.chooseAction(attack('SCRAP'), .p2),
        isA<PassCounterStepAction>(),
      );
    });
  });

  test('parts that make no sense are refused', () {
    void refuses(
      Map<String, Object?> effect, [
      Map<String, Object?> ability = const {},
    ]) => expect(
      () => SmallMatch([
        card('WRONG', effects: [effect], ability: ability),
      ]),
      throwsFormatException,
      reason: '$effect',
    );
    final hand = {'count': 1, 'against': at('hand')};
    refuses(_grant('noOnPlay', at('character', 'opponent')));
    refuses(_grant('cheaperNextPlay', at('leader'), {'against': at('hand')}));
    refuses(_grant('cheaperNextPlay', at('leader'), {'count': 1}));
    refuses(_grant('cheaperNextPlay', at('character'), hand));
    refuses(
      _grant('cheaperNextPlay', at('leader'), {
        'count': 1,
        'against': at('hand', 'opponent'),
      }),
    );
    refuses(_grant('cheaperNextPlay', at('leader', 'opponent'), hand));
    refuses(
      _grant('cheaperNextPlay', at('leader'), {
        'count': 1,
        'against': at('hand', 'self', {
          'cardTypes': ['event'],
        }),
      }),
    );
    for (final keyword in ['noOnPlay', 'paysToAttack', 'givenAbility']) {
      expect(
        () => SmallMatch([
          card(
            'WRONG',
            more: {
              'keywords': [keyword],
            },
          ),
        ]),
        throwsFormatException,
        reason: keyword,
      );
    }
    refuses(_grant('paysToAttack', at('character', 'opponent')));
    refuses(_grant('rush', at('character'), {'count': 1}));
    refuses(_grant('rush', at('character'), {'orEnergy': true}));
    refuses(_grant('notPlayedByEffects', at('character')));
    refuses(_grant('givenAbility', at('leader')));
    refuses(
      _grant('givenAbility', at('leader'), {
        'ability': {'id': 'x', 'trigger': 'onPlay', 'effects': drawOne},
      }),
    );
    refuses(
      {
        'kind': 'grantKeyword',
        'target': at('leader', 'opponent'),
        'keyword': 'energyStaysRested',
        'count': 1,
      },
      {'trigger': 'continuous'},
    );
  });
}

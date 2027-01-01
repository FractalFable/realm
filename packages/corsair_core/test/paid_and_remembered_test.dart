import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

Map<String, Object?> _happened(String what, [Map<String, Object?>? more]) => {
  'conditions': [
    {'kind': 'happenedThisTurn', 'what': what, ...?more},
  ],
};

final _toHand = {
  'kind': 'moveCards',
  'target': at('character', 'self', {'chosen': true}),
  'to': 'hand',
  'minTargets': 1,
};

final _match = SmallMatch([
  card(
    'BLUE',
    more: {
      'colors': ['blue'],
    },
  ),
  card('LANTERN', effects: drawOne, ability: {'trigger': 'lifeTrigger'}),
  card('TALL', more: {'cost': 8, 'power': 8000}),
  card('TWIN', more: {'name': 'PLAIN', 'power': 7000}),
  card(
    'BLOCKER',
    more: {
      'keywords': ['blocker'],
    },
  ),
  card(
    'PAINTER',
    effects: [
      {
        'kind': 'withTarget',
        'target': at('character', 'self', {'excludeSelf': true}),
        'minTargets': 1,
        'effects': [
          _toHand,
          {
            'kind': 'playCard',
            'target': at('hand', 'self', {'otherColorThanChosen': true}),
          },
        ],
      },
    ],
  ),
  card(
    'JUDGE',
    effects: [
      {
        'kind': 'withTarget',
        'target': at('character', 'opponent'),
        'effects': [
          for (final (key, delta) in [('chosen', -3000), ('notChosen', -2000)])
            {
              'kind': 'modifyPower',
              'target': at('character', 'opponent', {key: true}),
              'delta': delta,
              'duration': 'thisTurn',
            },
        ],
      },
      {
        'kind': 'koTarget',
        'target': at('character', 'opponent', {'maxPower': 3000}),
      },
    ],
  ),
  card(
    'HERALD',
    effects: [
      ...drawOne,
      {
        'kind': 'moveCards',
        'target': at('hand', 'self', {'paid': true}),
        'to': 'deckTop',
        'minTargets': 1,
      },
    ],
    ability: {
      'costs': [
        {'kind': 'revealFromHand', 'filter': at('hand'), 'count': 1},
      ],
    },
  ),
  card(
    'REVIVER',
    effects: [
      {
        'kind': 'playCard',
        'target': at('trash', 'self', {'namedAsPaid': true, 'minPower': 6000}),
      },
    ],
    ability: {
      'costs': [
        {'kind': 'trashFromHand', 'count': 1},
      ],
    },
  ),
  card(
    'WEIGHT',
    effects: [
      {
        'kind': 'modifyPower',
        'target': at('character', 'opponent'),
        'delta': -1000,
        'duration': 'thisTurn',
        'allTargets': true,
        'per': {'of': 'attachedToTarget'},
      },
    ],
  ),
  card(
    'SCALE',
    effects: [
      {
        'kind': 'koTarget',
        'target': at('character', 'opponent', {'costIsAttachedEnergy': true}),
      },
    ],
  ),
  card(
    'HEIR',
    effects: [
      {'kind': 'setBasePower', 'target': itself, 'sameBaseAs': at('leader')},
    ],
    ability: {'trigger': 'continuous'},
    more: {'power': 2000},
  ),
  card(
    'SORTER',
    effects: [
      {'kind': 'arrangeLife', 'firstToDeck': true},
    ],
  ),
  card(
    'MOURNER',
    effects: drawOne,
    ability: {'trigger': 'onLifeLost', 'watch': at('life')},
  ),
  card(
    'BURNER',
    effects: [
      {'kind': 'trashFaceUpLife'},
    ],
  ),
  card(
    'GALE',
    effects: [
      {'kind': 'bounceToHand', 'target': at('character', 'opponent')},
    ],
  ),
  card(
    'HAMMER',
    effects: [
      {'kind': 'koTarget', 'target': at('character', 'opponent')},
    ],
  ),
  card(
    'SAILOR',
    effects: drawOne,
    ability: {
      'trigger': 'onCharacterLeft',
      'watch': at('character', 'opponent'),
      'by': 'ownEffect',
      'to': 'hand',
    },
  ),
  card(
    'LEVELER',
    effects: [
      {'kind': 'returnEnergy', 'downTo': 'opponent'},
    ],
  ),
  card(
    'SPELL',
    effects: drawOne,
    ability: {'trigger': 'onPlay'},
    more: {'type': 'event', 'power': null},
  ),
  card(
    'TRICK',
    effects: drawOne,
    ability: {'trigger': 'onPlay'},
    more: {'type': 'event', 'power': null, 'cost': 1},
  ),
  card(
    'SCHOLAR',
    effects: drawOne,
    ability: _happened('eventPlayed', {'minBaseCost': 3}),
  ),
  card(
    'AVENGER',
    effects: drawOne,
    ability: _happened('characterKo', {'owner': 'opponent'}),
  ),
  card(
    'VULTURE',
    effects: [
      {
        'kind': 'modifyCost',
        'target': at('hand', 'self', {'onlySelf': true}),
        'delta': -2,
      },
    ],
    ability: {
      'trigger': 'continuous',
      ..._happened('lifeLost', {'owner': 'opponent'}),
    },
  ),
  card(
    'THIEF',
    effects: [
      {'kind': 'trashTopLife', 'count': 1, 'targetOwner': 'opponent'},
    ],
  ),
  card(
    'DONOR',
    effects: drawOne,
    ability: {
      'costs': [
        {'kind': 'takeLife', 'count': 1},
      ],
    },
  ),
  card(
    'SCOUT',
    effects: [
      {
        'kind': 'searchTopDeck',
        'lookCount': 3,
        'filter': at('deckTop'),
        'maxPicks': 2,
        'ifNone': drawOne,
      },
    ],
  ),
  card('DUELIST', effects: drawOne, ability: _happened('battledCharacter')),
  card(
    'PARRY',
    effects: [
      {'kind': 'conditional', ..._happened('eventPlayed'), 'effects': drawOne},
    ],
    ability: {'trigger': 'counter'},
    more: {'type': 'event', 'power': null, 'cost': 0},
  ),
  card(
    'SMITH',
    effects: [
      {
        'kind': 'grantKeyword',
        'target': itself,
        'keyword': 'moreAttributes',
        'attribute': 'slash',
        'duration': 'thisTurn',
        'minTargets': 1,
      },
    ],
  ),
  card(
    'FENCER',
    effects: drawOne,
    ability: {
      'conditions': [
        {
          'kind': 'matching',
          'filter': at('character', 'self', {'requiredAttribute': 'slash'}),
        },
      ],
    },
  ),
]);

void main() {
  test('a card of the same color as the chosen one does not fit', () {
    final state = _match.state(
      mine: ['PAINTER', 'TALL'],
      hand: ['PLAIN', 'BLUE'],
    );
    // TALL is the only one, so it goes back. It is red, as PLAIN is.
    final next = _match.use(state, 'painter');
    expect(idsOf(next.p1.hand), contains('tall'));
    expect(idsOf(next.p1.hand), contains('h_plain'));
    expect(idsOf(next.p1.characters), ['painter', 'h_blue']);
  });

  test('two cards get different amounts, and a third one can fall', () {
    var next = _match.use(
      _match.state(mine: ['JUDGE'], theirs: ['TALL', 'PLAIN', 'BLUE']),
      'judge',
    );
    next = _match.choose(next, ['tall']);
    expect(_match.choices(next), ['plain', 'blue']);
    next = _match.choose(next, ['plain']);
    expect(_match.power(next, 'tall'), 5000);
    // With 3000 power it is the only one that can be K.O.'d.
    expect(idsOf(next.p2.trash), ['plain']);
    expect(_match.power(next, 'blue'), 5000);
  });

  test('the revealed card goes on the deck after the draw', () {
    var next = _match.use(
      _match.state(mine: ['HERALD'], hand: ['BLUE', 'TALL']),
      'herald',
    );
    expect(_match.choices(next), ['h_blue', 'h_tall']);
    next = _match.choose(next, ['h_tall']);
    expect(idsOf(next.p1.hand), ['h_blue', 'p1_d0']);
    expect(next.p1.deck.first.instanceId, 'h_tall');
  });

  test('a cost without a choice is known to the effects, too', () {
    final next = _match.use(
      _match.state(mine: ['HERALD'], hand: ['TALL']),
      'herald',
    );
    expect(next.pendingPrompt, isNull);
    expect(next.p1.deck.first.instanceId, 'h_tall');
  });

  group('a card with the name of the one that paid', () {
    final state = _match.state(
      mine: ['REVIVER'],
      hand: ['PLAIN', 'BLUE'],
      trash: ['TWIN', 'TALL'],
    );

    test('comes from the trash', () {
      final next = _match.choose(_match.use(state, 'reviver'), ['h_plain']);
      expect(idsOf(next.p1.characters), ['reviver', 't_twin']);
    });

    test('is not there for another name', () {
      final next = _match.choose(_match.use(state, 'reviver'), ['h_blue']);
      expect(next.pendingPrompt, isNull);
      expect(idsOf(next.p1.characters), ['reviver']);
    });

    test('is what the bot pays for', () {
      // BLUE is worth no more than PLAIN, and TALL has no twin.
      final asked = _match.use(
        _match.state(
          mine: ['REVIVER'],
          hand: ['BLUE', 'PLAIN'],
          trash: ['TWIN'],
        ),
        'reviver',
      );
      final action = SoloBot(_match.catalog).chooseAction(asked, .p1);
      expect((action as SelectTargetsAction).targetInstanceIds, ['h_plain']);
    });
  });

  test('each card loses power for its own Energy', () {
    var state = _match.state(
      mine: ['WEIGHT'],
      theirs: ['TALL', 'PLAIN', 'BLUE'],
    );
    state = _match.changed(state, 'tall', (c) => c.copyWith(attachedEnergy: 3));
    state = _match.changed(state, 'blue', (c) => c.copyWith(attachedEnergy: 1));
    final next = _match.use(state, 'weight');
    // Energy gives power only in the turn of its player.
    expect(_match.power(next, 'tall'), 5000);
    expect(_match.power(next, 'plain'), 5000);
    expect(_match.power(next, 'blue'), 4000);
  });

  test('a cost can be compared with the Energy on the card', () {
    final state = _match.state(mine: ['SCALE'], theirs: ['TALL', 'PLAIN']);
    GameState withEnergy(int count) => _match.changed(
      state,
      'plain',
      (c) => c.copyWith(attachedEnergy: count),
    );
    for (final (count, falls) in [(2, false), (3, true), (4, false)]) {
      final next = _match.use(withEnergy(count), 'scale');
      expect(next.findInPlay('plain') == null, falls, reason: '$count');
    }
  });

  test('base power follows the Leader, but not what is added to it', () {
    final state = _match
        .state(mine: ['HEIR'])
        .copyWith(
          powerModifiers: const [
            StatModifier(
              targetInstanceId: 'p1_leader',
              delta: 3000,
              duration: .thisTurn,
              sourceSeat: .p1,
            ),
            StatModifier(
              targetInstanceId: 'p1_leader',
              delta: 7000,
              duration: .thisTurn,
              sourceSeat: .p1,
              isBase: true,
            ),
          ],
        );
    expect(_match.power(state, 'p1_leader'), 10000);
    expect(_match.power(state, 'heir'), 7000);
  });

  group('one Life card goes on the deck', () {
    final state = _match.state(
      mine: ['SORTER', 'MOURNER'],
      life: ['PLAIN', 'TALL', 'BLUE'],
    );

    test('and the others go back in any order', () {
      final up = state.withBoard(
        .p1,
        state.p1.copyWith(
          life: [for (final c in state.p1.life) c.copyWith(faceUp: true)],
        ),
      );
      final asked = _match.use(up, 'sorter');
      final next = _match.act(
        asked,
        const ArrangeCardsAction(top: ['l_tall', 'l_blue', 'l_plain']),
      );
      expect(idsOf(next.p1.life), ['l_blue', 'l_plain']);
      expect(next.p1.life.every((c) => c.faceUp), isTrue);
      // The other one reacts to the lost Life, and draws it at once.
      expect(idsOf(next.p1.hand), ['l_tall']);
      expect(next.p1.hand.single.faceUp, isFalse);
    });

    test('and only its player sees which', () {
      final next = _match.act(
        _match.use(state, 'sorter'),
        const ArrangeCardsAction(top: ['l_tall', 'l_blue', 'l_plain']),
      );
      String seen(ViewerRole viewer) => [
        for (final entry in projectGameState(next, viewer).log)
          if (entry.type == 'cardsArranged') entry.message,
      ].join();
      expect(seen(.p1), contains('TALL'));
      expect(seen(.p2), isNot(contains('TALL')));
      expect(seen(.p2), contains('on top of the deck'));
    });

    test('and the prompt says so to the screen', () {
      final view = projectGameState(_match.use(state, 'sorter'), .p1);
      final prompt =
          ProjectedGameState.fromJson(view.toJson()).pendingPrompt!
              as VisiblePrompt;
      expect((prompt.prompt as ArrangeCardsPrompt).firstToDeck, isTrue);
    });

    test('and the bot keeps a life trigger there', () {
      final asked = _match.use(
        _match.state(mine: ['SORTER'], life: ['LANTERN', 'BLUE']),
        'sorter',
      );
      final action = SoloBot(_match.catalog).chooseAction(asked, .p1);
      expect((action as ArrangeCardsAction).top, ['l_blue', 'l_lantern']);
    });
  });

  test('all face-up Life goes to the trash', () {
    final state = _match.state(
      mine: ['BURNER', 'MOURNER'],
      life: ['PLAIN', 'TALL', 'BLUE'],
    );
    final up = state.withBoard(
      .p1,
      state.p1.copyWith(
        life: [
          for (final c in state.p1.life)
            c.copyWith(faceUp: c.instanceId != 'l_tall'),
        ],
      ),
    );
    final next = _match.use(up, 'burner');
    expect(idsOf(next.p1.life), ['l_tall']);
    expect(idsOf(next.p1.trash), ['l_plain', 'l_blue']);
    expect(next.p1.trash.any((c) => c.faceUp), isFalse);
    expect(next.p1.hand, hasLength(1));
    expect(_match.use(state, 'burner').p1.life, hasLength(3));
  });

  test('a card that returns to the hand is told from one that falls', () {
    final state = _match.state(
      mine: ['SAILOR', 'GALE', 'HAMMER'],
      theirs: ['PLAIN', 'TALL'],
    );
    final returned = _match.choose(_match.use(state, 'gale'), ['plain']);
    expect(returned.p1.hand, hasLength(1));
    final fallen = _match.choose(_match.use(state, 'hammer'), ['plain']);
    expect(fallen.p1.hand, isEmpty);
  });

  group('Energy goes back until both have the same', () {
    GameState withTheirs(int count) {
      final state = _match.state(mine: ['LEVELER']);
      return state.withBoard(
        .p2,
        state.p2.copyWith(
          activeEnergy: count,
          restedEnergy: 0,
          energyDeck: 10 - count,
        ),
      );
    }

    int energyOf(GameState state) => state.p1.totalEnergy - state.p1.energyDeck;

    test('and the player chooses which', () {
      var next = _match.use(withTheirs(3), 'leveler');
      next = _match.choose(next, [ReturnEnergyEffect.active]);
      next = _match.choose(next, [ReturnEnergyEffect.rested]);
      expect(energyOf(next), 3);
      expect(next.p1.activeEnergy, 2);
    });

    test('and nothing happens to a player who has less', () {
      final next = _match.use(withTheirs(8), 'leveler');
      expect(energyOf(next), 5);
      expect(next.pendingPrompt, isNull);
    });
  });

  group('a card asks what has happened in this turn', () {
    test('an Event with a high cost', () {
      final state = _match.state(mine: ['SCHOLAR'], hand: ['SPELL', 'TRICK']);
      expect(_match.canUse(state, 'scholar'), isFalse);
      expect(_match.canUse(_match.play(state, 'trick'), 'scholar'), isFalse);
      final next = _match.play(state, 'spell');
      expect(_match.canUse(next, 'scholar'), isTrue);
      final view = projectGameState(next, .p1);
      expect(
        ProjectedGameState.fromJson(view.toJson()).remembered,
        next.remembered,
      );
      expect(_match.endTurn(next).remembered, isEmpty);
    });

    test('a Character of the opponent that has fallen', () {
      final state = _match.state(
        mine: ['AVENGER', 'HAMMER', 'GALE'],
        theirs: ['PLAIN', 'TALL'],
      );
      final returned = _match.choose(_match.use(state, 'gale'), ['plain']);
      expect(_match.canUse(returned, 'avenger'), isFalse);
      final fallen = _match.choose(_match.use(state, 'hammer'), ['plain']);
      expect(_match.canUse(fallen, 'avenger'), isTrue);
    });

    test('a battle with a Character, also one that blocks', () {
      final state = _match.rested(
        _match.state(mine: ['DUELIST'], theirs: ['TALL', 'BLOCKER']),
        'tall',
      );
      final after = _match.letThrough(_match.attack(state, 'duelist', 'tall'));
      expect(_match.canUse(after, 'duelist'), isTrue);
      final leader = _match.attack(state, 'duelist', 'p2_leader');
      expect(_match.canUse(_match.letThrough(leader), 'duelist'), isFalse);
      final blocked = _match.letThrough(
        _match.act(
          leader,
          const DeclareBlockerAction(blockerInstanceId: 'blocker'),
        ),
      );
      expect(_match.canUse(blocked, 'duelist'), isTrue);
    });

    test('a card that comes back has not battled', () {
      final battled = _match.letThrough(
        _match.attack(
          _match.rested(
            _match.state(mine: ['DUELIST'], theirs: ['PLAIN']),
            'plain',
          ),
          'duelist',
          'plain',
        ),
      );
      final board = battled.p1;
      final back = battled.withBoard(
        .p1,
        board.copyWith(characters: const [], hand: board.characters),
      );
      final next = _match.act(
        back,
        const PlayCardAction(handInstanceId: 'duelist'),
      );
      expect(_match.canUse(battled, 'duelist'), isTrue);
      expect(_match.canUse(next, 'duelist'), isFalse);
    });

    test('an Event that counters, about itself', () {
      final attacked = _match.attack(
        _match.state(mine: ['PLAIN'], theirHand: ['PARRY']),
        'p1_leader',
        'p2_leader',
      );
      final next = _match.act(
        attacked,
        const PlayCounterCardAction(handInstanceId: 'h_parry'),
      );
      expect(next.p2.hand, hasLength(1));
    });

    test('and nothing is kept that no card asks for', () {
      final plain = SmallMatch([
        card(
          'SPELL',
          effects: drawOne,
          ability: {'trigger': 'onPlay'},
          more: {'type': 'event', 'power': null},
        ),
      ]);
      expect(
        plain.play(plain.state(hand: ['SPELL']), 'spell').remembered,
        isEmpty,
      );
    });
  });

  group('a card is cheaper after the opponent lost Life', () {
    // It costs 3, and there is 1 active Energy when it is played.
    GameState poor(GameState state) => state.withBoard(
      .p1,
      state.p1.copyWith(activeEnergy: 1, restedEnergy: 4),
    );
    bool canPlay(GameState state) => _match.engine
        .legalActions(poor(state), .p1)
        .any((a) => a is PlayCardAction && a.handInstanceId == 'h_vulture');

    test('by damage, until the turn is over', () {
      final state = _match.state(mine: ['PLAIN'], hand: ['VULTURE']);
      expect(canPlay(state), isFalse);
      final hit = _match.letThrough(_match.attack(state, 'plain', 'p2_leader'));
      expect(hit.p2.life, hasLength(3));
      expect(canPlay(hit), isTrue);
      expect(_match.endTurn(hit).remembered, isEmpty);
    });

    test('by an effect', () {
      final state = _match.state(mine: ['THIEF'], hand: ['VULTURE']);
      expect(canPlay(_match.use(state, 'thief')), isTrue);
    });

    test('but not after its own player lost some', () {
      final state = _match.state(mine: ['DONOR'], hand: ['VULTURE']);
      final next = _match.use(state, 'donor');
      expect(next.p1.life, hasLength(3));
      expect(next.remembered, hasLength(1));
      expect(canPlay(next), isFalse);
    });

    test('and nobody is told which card it was', () {
      final next = _match.use(
        _match.state(mine: ['THIEF'], hand: ['VULTURE']),
        'thief',
      );
      expect(next.remembered.single.cardId, 'p2_leader');
      final view = projectGameState(next, .p1);
      expect(
        ProjectedGameState.fromJson(view.toJson()).remembered,
        next.remembered,
      );
    });
  });

  group('a search with something for those who take nothing', () {
    GameState look(String id) => _match.use(_match.state(mine: [id]), 'scout');

    test('does it if the player takes none', () {
      final state = look('SCOUT');
      final next = _match.act(state, const SelectRevealedCardAction());
      // The three cards are at the bottom before one is drawn.
      expect(idsOf(next.p1.hand), ['p1_d3']);
      expect(idsOf(next.p1.deck).sublist(15), [
        'p1_d19',
        'p1_d0',
        'p1_d1',
        'p1_d2',
      ]);
    });

    test('does not if they take one of two', () {
      var next = _match.act(
        look('SCOUT'),
        const SelectRevealedCardAction(chosenInstanceId: 'p1_d1'),
      );
      next = _match.act(next, const SelectRevealedCardAction());
      expect(next.pendingPrompt, isNull);
      expect(idsOf(next.p1.hand), ['p1_d1']);
    });
  });

  test('an attribute that an effect gives counts for this turn', () {
    final state = _match.state(mine: ['SMITH', 'FENCER']);
    expect(_match.canUse(state, 'fencer'), isFalse);
    final next = _match.use(state, 'smith');
    expect(_match.canUse(next, 'fencer'), isTrue);
    final view = projectGameState(next, .p2);
    expect(
      ProjectedGameState.fromJson(view.toJson())
          .keywordModifiers
          .single
          .attribute,
      CardAttribute.slash,
    );
    expect(_match.endTurn(next).keywordModifiers, isEmpty);
  });

  test('parts that make no sense are refused', () {
    void refuses(
      List<Map<String, Object?>> effects, [
      Map<String, Object?> ability = const {},
    ]) => expect(
      () => SmallMatch([card('WRONG', effects: effects, ability: ability)]),
      throwsFormatException,
      reason: '$effects $ability',
    );
    final paid = {
      'kind': 'moveCards',
      'target': at('trash', 'self', {'paid': true}),
      'to': 'hand',
    };
    refuses([paid]);
    refuses(
      [paid],
      {
        'costs': [
          {'kind': 'restEnergy', 'amount': 1},
        ],
      },
    );
    // Only one cost can say which cards paid, and how many.
    refuses(
      [paid],
      {
        'costs': [
          {'kind': 'trashFromHand', 'count': 1},
          {
            'kind': 'modifyPower',
            'target': at('character'),
            'delta': -1000,
            'duration': 'thisTurn',
          },
        ],
      },
    );
    refuses(
      [paid],
      {
        'costs': [
          {'kind': 'restEnergy', 'amount': 1, 'orMore': true},
          {'kind': 'trashFromHand', 'count': 1},
        ],
      },
    );
    refuses(
      [
        paid,
        {
          'kind': 'draw',
          'count': 1,
          'per': {'of': 'paid'},
        },
      ],
      {
        'costs': [
          {'kind': 'trashFromHand', 'count': 1},
          {'kind': 'restEnergy', 'amount': 1, 'orMore': true},
        ],
      },
    );
    refuses([
      {
        'kind': 'koTarget',
        'target': at('character', 'opponent', {'notChosen': true}),
      },
    ]);
    refuses([
      {'kind': 'arrangeLife', 'firstToDeck': true, 'owner': 'opponent'},
    ]);
    refuses(
      [
        {
          'kind': 'modifyPower',
          'target': itself,
          'delta': 1000,
          'per': {'of': 'attachedToTarget'},
        },
      ],
      {'trigger': 'continuous'},
    );
    for (final keyword in [
      {'keyword': 'moreAttributes'},
      {'keyword': 'rush', 'attribute': 'slash'},
    ]) {
      refuses([
        {
          'kind': 'grantKeyword',
          'target': itself,
          'duration': 'thisTurn',
          ...keyword,
        },
      ]);
    }
    refuses(drawOne, _happened('battledCharacter', {'minBaseCost': 3}));
    refuses(drawOne, _happened('lifeLost', {'minBaseCost': 3}));
    for (final both in [
      {'paid': true, 'chosen': true},
      {
        'namedAsPaid': true,
        'names': ['PLAIN'],
      },
    ]) {
      refuses(
        [
          {'kind': 'playCard', 'target': at('trash', 'self', both)},
        ],
        {
          'costs': [
            {'kind': 'trashFromHand', 'count': 1},
          ],
        },
      );
    }
    refuses([
      {
        'kind': 'setBasePower',
        'target': itself,
        'duration': 'thisTurn',
        for (final from in ['sameAs', 'sameBaseAs']) from: at('leader'),
      },
    ]);
  });
}

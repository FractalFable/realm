import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

Map<String, Object?> _by(String kind, List<Map<String, Object?>> effects) => {
  'kind': kind,
  'effects': effects,
};

const _drawTwo = [
  {'kind': 'draw', 'count': 2},
];

const _spy = {'owner': 'opponent', 'zone': 'character'};

final SmallMatch _match = SmallMatch([
  card(
    'LULLABY',
    effects: [
      {'kind': 'restTarget', 'target': at('character', 'opponent')},
    ],
  ),
  // The same, but not of a Character.
  card(
    'STORM',
    effects: [
      {'kind': 'restTarget', 'target': at('character', 'opponent')},
    ],
    ability: {'trigger': 'onPlay'},
    more: {'type': 'event', 'power': null, 'cost': 1},
  ),
  card(
    'RESTLESS',
    effects: [
      {'kind': 'setActive', 'target': itself, 'minTargets': 1},
    ],
    ability: {
      'trigger': 'onRested',
      'by': 'opponentCharacter',
      'optional': true,
      'costs': [
        {'kind': 'returnEnergy', 'amount': 1},
      ],
    },
  ),
  card(
    'STANDIN',
    effects: const [],
    ability: {
      'trigger': 'insteadOfRest',
      'by': 'opponentCharacter',
      'optional': true,
      'costs': [
        {
          'kind': 'restCards',
          'target': at('character', 'self', {
            'mustBeActive': true,
            'excludeSelf': true,
          }),
          'count': 1,
        },
      ],
    },
    more: {
      'keywords': ['blocker'],
    },
  ),
  for (final (id, more) in [
    ('CUSHION', {'cost': 1, 'power': 1000}),
    ('BULWARK', {'cost': 8, 'power': 9000}),
  ])
    card(
      id,
      effects: const [],
      ability: {
        'trigger': 'insteadOfDamage',
        'optional': true,
        'costs': [
          {'kind': 'trashSelf'},
        ],
      },
      more: more,
    ),
  card(
    'BRUTE',
    more: {
      'power': 9000,
      'keywords': ['doubleAttack'],
    },
  ),
  card(
    'BOMB',
    effects: [
      {'kind': 'dealDamage', 'owner': 'opponent', 'count': 2},
      ...drawOne,
    ],
  ),
  card(
    'STOIC',
    effects: drawOne,
    ability: {
      'trigger': 'onDamage',
      'orTrigger': 'onCharacterKo',
      'orWatch': at('character', 'self', {'minBasePower': 6000}),
      'oncePerTurn': true,
    },
    more: {'type': 'leader', 'life': 4, 'cost': null},
  ),
  card('GIANT', more: {'power': 6000, 'cost': 8}),
  card(
    'KEEN',
    effects: drawOne,
    ability: {
      'trigger': 'onCharacterPlayed',
      'watch': at('character', 'opponent', {'minBaseCost': 8}),
      'orTrigger': 'onCharacterPlayed',
      'orWatch': _spy,
      'orBy': 'opponentCharacter',
      'oncePerTurn': true,
      'optional': true,
    },
    more: {'type': 'leader', 'life': 4, 'cost': null},
  ),
  for (final (id, more) in [
    ('DOOR', const <String, Object?>{}),
    ('GATE', const {'type': 'event', 'power': null, 'cost': 1}),
  ])
    card(
      id,
      effects: [
        {'kind': 'playCard', 'target': at('hand')},
      ],
      ability: {if (more.isNotEmpty) 'trigger': 'onPlay'},
      more: more,
    ),
  card(
    'COMET',
    effects: [
      _by('atEndOfBattle', [
        {
          'kind': 'moveCards',
          'target': itself,
          'to': 'deckBottom',
          'minTargets': 1,
        },
      ]),
    ],
    ability: {'trigger': 'whenAttacking'},
    more: {'power': 9000},
  ),
  card(
    'TAX',
    effects: [
      _by('atOpponentsMain', [
        {'kind': 'restEnergyCards', 'owner': 'opponent', 'count': 1},
      ]),
    ],
    ability: {'trigger': 'onPlay'},
    more: {'cost': 1},
  ),
  card(
    'TRADE',
    effects: [
      {
        'kind': 'mayDo',
        'effects': [
          {
            'kind': 'bounceToHand',
            'target': at('character', 'opponent'),
            'minTargets': 1,
          },
        ],
        'ifDone': [
          _by('opponentDoes', [
            {
              'kind': 'playCard',
              'target': at('hand', 'self', {'maxCost': 4}),
            },
          ]),
          ...drawOne,
        ],
      },
    ],
  ),
  card(
    'BREAKER',
    effects: [
      {
        'kind': 'modifyPower',
        'target': itself,
        'delta': 1000,
        'duration': 'thisTurn',
      },
    ],
    ability: {
      'costs': [
        {'kind': 'detachEnergy', 'amount': 2},
      ],
    },
  ),
  card(
    'MIMIC',
    effects: [
      {'kind': 'useLifeTrigger', 'target': at('hand')},
    ],
  ),
  card(
    'JUMPER',
    effects: [
      {
        'kind': 'playCard',
        'target': at('trash', 'self', {'onlySelf': true}),
        'minTargets': 1,
      },
    ],
    ability: {'trigger': 'lifeTrigger'},
  ),
  card('LUCK', effects: drawOne, ability: {'trigger': 'lifeTrigger'}),
  card(
    'RALLY',
    effects: [
      {
        'kind': 'searchDeck',
        'filter': at('deckTop', 'self', {
          'names': ['PLAIN', 'GIANT', 'LUCK'],
          'differentNames': true,
        }),
        'maxPicks': 5,
        'to': 'play',
        'orTrash': true,
      },
    ],
  ),
  card(
    'CHORUS',
    effects: [
      {
        'kind': 'restTarget',
        'target': at('character', 'opponent'),
        'maxTargets': 2,
      },
    ],
  ),
  card(
    'PUPPET',
    effects: [
      _by('opponentDoes', [
        {'kind': 'restTarget', 'target': at('character'), 'minTargets': 1},
      ]),
    ],
  ),
  card(
    'SCOUT',
    effects: [
      {
        'kind': 'searchTopDeck',
        'lookCount': 3,
        'filter': at('deckTop'),
        'to': 'play',
      },
    ],
    ability: {'trigger': 'lifeTrigger'},
  ),
  card(
    'SWAP',
    effects: _drawTwo,
    ability: {
      'trigger': 'lifeTrigger',
      'costs': [
        {'kind': 'trashFromHand', 'count': 1},
      ],
    },
  ),
]);

final _bot = SoloBot(_match.catalog);

/// [state] after the bot has answered, for the player who is asked.
GameState _byBot(GameState state) =>
    _match.act(state, _bot.chooseAction(state, state.pendingPrompt!.player));

int _energyOf(PlayerBoardState board) =>
    board.activeEnergy +
    board.restedEnergy +
    [
      board.leader,
      ...board.characters,
    ].fold(0, (sum, card) => sum + card.attachedEnergy);

void main() {
  group('what a Character of the opponent does', () {
    test('starts an ability that asks for that', () {
      final asked = _match.use(
        _match.state(mine: ['LULLABY'], theirs: ['RESTLESS']),
        'lullaby',
      );
      expect(asked.pendingPrompt, isA<ConfirmAbilityPrompt>());
      final next = _match.answer(asked, yes: true);
      expect(next.p2.characters.single.rested, isFalse);
      expect(_energyOf(next.p2), 4);
    });

    test('is not what an Event does', () {
      final next = _match.play(
        _match.state(hand: ['STORM'], theirs: ['RESTLESS']),
        'storm',
      );
      expect(next.pendingPrompt, isNull);
      expect(next.p2.characters.single.rested, isTrue);
    });

    test('can be a Character that comes into play, whatever it costs', () {
      GameState state(List<String> mine, List<String> hand) =>
          _match.state(mine: mine, hand: hand, theirLeader: 'KEEN');
      final asked = _match.use(state(['DOOR'], ['PLAIN']), 'door');
      expect(asked.pendingPrompt, isA<ConfirmAbilityPrompt>());
      expect(_match.answer(asked, yes: true).p2.hand, hasLength(1));

      final byEvent = _match.play(state([], ['GATE', 'PLAIN']), 'gate');
      expect(byEvent.pendingPrompt, isNull);
      expect(byEvent.p1.characters, hasLength(1));
      final big = _match.play(state([], ['GATE', 'GIANT']), 'gate');
      expect(big.pendingPrompt, isA<ConfirmAbilityPrompt>());
    });

    test('is not its life trigger, also after a search', () {
      final asked = _match.act(
        _match.letThrough(
          _match.attack(
            _match.state(
              mine: ['PLAIN'],
              leader: 'KEEN',
              theirLife: ['SCOUT', 'PLAIN'],
            ),
            'plain',
            'p2_leader',
          ),
        ),
        const ResolveLifeTriggerAction(activateTrigger: true),
      );
      final next = _match.act(
        asked,
        const SelectRevealedCardAction(chosenInstanceId: 'p2_d0'),
      );
      expect(next.p2.characters, hasLength(1));
      expect(next.pendingPrompt, isNull);
    });

    test('asks once if both reasons are there', () {
      final asked = _match.use(
        _match.state(mine: ['DOOR'], hand: ['GIANT'], theirLeader: 'KEEN'),
        'door',
      );
      expect(asked.pendingPrompt, isA<ConfirmAbilityPrompt>());
      expect(_match.answer(asked, yes: false).pendingPrompt, isNull);
    });
  });

  group('instead of being rested', () {
    GameState asked(List<String> theirs) => _match.choose(
      _match.use(_match.state(mine: ['LULLABY'], theirs: theirs), 'lullaby'),
      ['standin'],
    );

    test('another one can rest', () {
      final next = _match.answer(asked(['STANDIN', 'PLAIN']), yes: true);
      expect(next.findInPlay('standin')!.$2.rested, isFalse);
      expect(next.findInPlay('plain')!.$2.rested, isTrue);
    });

    test('it is rested if its player does not want that', () {
      final next = _match.answer(asked(['STANDIN', 'PLAIN']), yes: false);
      expect(next.findInPlay('standin')!.$2.rested, isTrue);
      expect(next.findInPlay('plain')!.$2.rested, isFalse);
    });

    test('nothing is asked about an Event or without another one', () {
      final alone = _match.use(
        _match.state(mine: ['LULLABY'], theirs: ['STANDIN']),
        'lullaby',
      );
      expect(alone.pendingPrompt, isNull);
      expect(alone.p2.characters.single.rested, isTrue);
      final event = _match.choose(
        _match.play(
          _match.state(hand: ['STORM'], theirs: ['STANDIN', 'PLAIN']),
          'storm',
        ),
        ['standin'],
      );
      expect(event.pendingPrompt, isNull);
    });

    test('one that has paid for another is not asked about again', () {
      final asked = _match.choose(
        _match.use(
          _match.state(mine: ['CHORUS'], theirs: ['STANDIN', 'STANDIN']),
          'chorus',
        ),
        ['standin', 'standin2'],
      );
      final next = _match.answer(asked, yes: true);
      expect(next.pendingPrompt, isNull);
      expect([for (final c in next.p2.characters) c.rested], [false, true]);
    });

    test('nothing is asked about what its own player does', () {
      final next = _match.choose(
        _match.use(
          _match.state(mine: ['PUPPET'], theirs: ['STANDIN', 'PLAIN']),
          'puppet',
        ),
        ['standin'],
      );
      expect(next.pendingPrompt, isNull);
      expect(next.findInPlay('standin')!.$2.rested, isTrue);
    });

    test('the bot keeps the one that can block', () {
      expect(
        _byBot(asked(['STANDIN', 'PLAIN'])).findInPlay('standin')!.$2.rested,
        isFalse,
      );
    });
  });

  group('instead of damage', () {
    GameState hit({List<String>? life, String attacker = 'BRUTE'}) =>
        _match.letThrough(
          _match.attack(
            _match.state(
              mine: [attacker],
              theirs: ['CUSHION'],
              theirLife: life,
            ),
            attacker.toLowerCase(),
            'p2_leader',
          ),
        );

    test('a card goes, for all the damage of the attack', () {
      final next = _match.answer(hit(), yes: true);
      expect(next.p2.life, hasLength(4));
      expect(next.p2.characters, isEmpty);
      expect(next.battle, isNull);
      expect(next.activePlayer, PlayerSeat.p1);
      final hurt = _match.answer(hit(), yes: false);
      expect(hurt.p2.life, hasLength(2));
      expect(hurt.p2.characters, hasLength(1));
    });

    test('also when it would be the last', () {
      final asked = hit(life: []);
      expect(_match.answer(asked, yes: true).isGameOver, isFalse);
      expect(_match.answer(asked, yes: false).winner, PlayerSeat.p1);
      expect(_byBot(asked).isGameOver, isFalse);
    });

    test('is nothing for an attack that fails', () {
      final failed = _match.letThrough(
        _match.attack(
          _match.changed(
            _match.state(mine: ['CUSHION'], theirs: ['CUSHION']),
            'cushion',
            (card) => card,
          ),
          'cushion',
          'p2_leader',
        ),
      );
      expect(failed.pendingPrompt, isNull);
    });

    test('works for an effect, which then goes on', () {
      final asked = _match.use(
        _match.state(mine: ['BOMB'], theirs: ['CUSHION']),
        'bomb',
      );
      final saved = _match.answer(asked, yes: true);
      expect(saved.p2.life, hasLength(4));
      expect(saved.p1.hand, hasLength(1));
      final hurt = _match.answer(asked, yes: false);
      expect(hurt.pendingPrompt, isNull);
      expect(hurt.p2.life, hasLength(2));
      expect(hurt.p1.hand, hasLength(1));
    });

    test('is nothing for an attack on a Character', () {
      final next = _match.letThrough(
        _match.attack(
          _match.rested(
            _match.state(mine: ['BRUTE'], theirs: ['CUSHION', 'PLAIN']),
            'plain',
          ),
          'brute',
          'plain',
        ),
      );
      expect(next.pendingPrompt, isNull);
      expect(idsOf(next.p2.characters), ['cushion']);
    });

    test('the bot gives a small card for a Life, but not a big one', () {
      List<String> left(String card) => idsOf(
        _byBot(
          _match.letThrough(
            _match.attack(
              _match.state(mine: ['PLAIN'], theirs: [card]),
              'plain',
              'p2_leader',
            ),
          ),
        ).p2.characters,
      );
      expect(left('CUSHION'), isEmpty);
      expect(left('BULWARK'), ['bulwark']);
    });
  });

  group('after damage', () {
    test('of an attack, once for a turn', () {
      final next = _match.letThrough(
        _match.attack(
          _match.state(mine: ['BRUTE'], theirLeader: 'STOIC'),
          'brute',
          'p2_leader',
        ),
      );
      // Two Life cards and the one that it drew.
      expect(next.p2.hand, hasLength(3));
    });

    test('of an effect, and after its life trigger', () {
      final asked = _match.use(
        _match.state(
          mine: ['BOMB'],
          theirLeader: 'STOIC',
          theirLife: ['LUCK', 'PLAIN'],
        ),
        'bomb',
      );
      expect(asked.pendingPrompt, isA<LifeTriggerPrompt>());
      expect(asked.p2.hand, isEmpty);
      final next = _match.act(
        asked,
        const ResolveLifeTriggerAction(activateTrigger: true),
      );
      expect(next.p2.hand, hasLength(3));
      expect(next.p2.life, isEmpty);
    });

    test('or for a strong Character, but not for a weak one', () {
      int drawn(String target) => _match
          .letThrough(
            _match.attack(
              _match.rested(
                _match.state(
                  mine: ['BRUTE'],
                  theirs: [target],
                  theirLeader: 'STOIC',
                ),
                target.toLowerCase(),
              ),
              'brute',
              target.toLowerCase(),
            ),
          )
          .p2
          .hand
          .length;
      expect(drawn('GIANT'), 1);
      expect(drawn('PLAIN'), 0);
    });
  });

  group('put off', () {
    test('until the end of the battle', () {
      final state = _match.state(mine: ['COMET']);
      final attack = _match.attack(state, 'comet', 'p2_leader');
      expect(attack.p1.characters, hasLength(1));
      final next = _match.letThrough(attack);
      expect(next.battle, isNull);
      expect(next.p1.characters, isEmpty);
      expect(next.p1.deck.last.instanceId, 'comet');
      expect(next.p2.life, hasLength(3));
    });

    test('until the opponent can act', () {
      var next = _match.play(_match.state(hand: ['TAX']), 'tax');
      expect(next.p2.activeEnergy, 3);
      next = _match.endTurn(next);
      expect(next.activePlayer, PlayerSeat.p2);
      expect(next.p2.activeEnergy, 6);
      expect(next.p2.restedEnergy, 1);
      next = _match.endTurn(_match.endTurn(next));
      expect(next.p2.restedEnergy, 0);
    });
  });

  group('what the opponent does', () {
    GameState traded({required bool yes}) => _match.option(
      _match.use(
        _match.state(
          mine: ['TRADE'],
          theirs: ['PLAIN'],
          theirHand: ['STOIC', 'GIANT', 'LUCK'].sublist(1),
        ),
        'trade',
      ),
      yes ? 0 : 1,
    );

    test('is their choice, and the rest follows', () {
      final asked = traded(yes: true);
      final prompt = asked.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.player, PlayerSeat.p2);
      expect(prompt.candidateInstanceIds, unorderedEquals(['h_luck', 'plain']));
      expect(asked.p1.hand, isEmpty);
      final next = _match.choose(asked, ['h_luck']);
      expect(next.p2.characters.single.cardId, 'LUCK');
      expect(next.p1.hand, hasLength(1));
      expect(_match.choose(asked, []).p2.characters, isEmpty);
      expect(_byBot(asked).p2.characters, hasLength(1));
    });

    test('does not happen without what it is for', () {
      final next = traded(yes: false);
      expect(next.pendingPrompt, isNull);
      expect(next.p2.characters.single.cardId, 'PLAIN');
      expect(next.p1.hand, isEmpty);
    });
  });

  group('Energy of cards as a cost', () {
    GameState ready(int onLeader, int onCard) => _match.changed(
      _match.changed(
        _match.state(mine: ['BREAKER']),
        'p1_leader',
        (card) => card.copyWith(attachedEnergy: onLeader),
      ),
      'breaker',
      (card) => card.copyWith(attachedEnergy: onCard),
    );

    test('goes back beside them, rested', () {
      final next = _match.use(ready(2, 0), 'breaker');
      expect(next.p1.leader.attachedEnergy, 0);
      expect(next.p1.restedEnergy, 4);
      expect(next.p1.energyDeck, 5);
      expect(_match.power(next, 'breaker'), 6000);
    });

    test('is chosen one by one', () {
      var next = _match.use(ready(2, 1), 'breaker');
      expect(_match.choices(next), ['p1_leader', 'breaker']);
      next = _match.choose(next, ['breaker']);
      expect(next.pendingPrompt, isNull);
      expect(next.p1.leader.attachedEnergy, 1);
      expect(_energyOf(next.p1), 8);
    });

    test('has to be there', () {
      expect(_match.canUse(ready(1, 0), 'breaker'), isFalse);
      expect(_match.canUse(ready(1, 1), 'breaker'), isTrue);
    });

    test('comes from a card that is done, if the bot chooses', () {
      final next = _byBot(
        _match.use(_match.rested(ready(2, 2), 'breaker'), 'breaker'),
      );
      expect(next.findInPlay('breaker')!.$2.attachedEnergy, 1);
      expect(next.p1.leader.attachedEnergy, 2);
    });
  });

  group('a life trigger from the hand', () {
    test('leaves its card there', () {
      final next = _match.use(
        _match.state(mine: ['MIMIC'], hand: ['LUCK']),
        'mimic',
      );
      expect(idsOf(next.p1.hand), contains('h_luck'));
      expect(next.p1.hand, hasLength(2));
      // The opponent sees the card, which stays hidden otherwise.
      expect(
        next.log
            .firstWhere((entry) => entry.type == 'lifeTriggerActivated')
            .revealedCardIds,
        ['LUCK'],
      );
    });

    test('can be paid with its card, which is in the hand', () {
      final next = _match.use(
        _match.state(mine: ['MIMIC'], hand: ['SWAP']),
        'mimic',
      );
      expect(idsOf(next.p1.trash), ['h_swap']);
      expect(next.p1.hand, hasLength(2));
    });

    test('plays its card from there', () {
      final next = _match.use(
        _match.state(mine: ['MIMIC'], hand: ['JUMPER']),
        'mimic',
      );
      expect(next.p1.hand, isEmpty);
      expect(idsOf(next.p1.characters), ['mimic', 'h_jumper']);
      // The table tells the players about such a card by these texts.
      for (final type in ['lifeTriggerActivated', 'cardPlayed']) {
        final entry = next.log.firstWhere((entry) => entry.type == type);
        expect(entry.message, contains('JUMPER (JUMPER)'));
      }
    });

    test('is the best one for the bot, and none if none helps', () {
      final asked = _match.use(
        _match.state(mine: ['MIMIC'], hand: ['PLAIN', 'LUCK', 'JUMPER']),
        'mimic',
      );
      expect(idsOf(_byBot(asked).p1.characters), contains('h_jumper'));
      final none = _match.use(
        _match.state(mine: ['MIMIC'], hand: ['PLAIN', 'PLAIN']),
        'mimic',
      );
      expect(_byBot(none).p1.hand, hasLength(2));
    });
  });

  group('a search of the deck and the trash', () {
    GameState picked(GameState state, String id) =>
        _match.act(state, SelectRevealedCardAction(chosenInstanceId: id));

    test('plays cards of both with different names', () {
      final asked = _match.use(
        _match.state(mine: ['RALLY'], trash: ['GIANT', 'LUCK', 'BOMB']),
        'rally',
      );
      List<String> eligible(GameState state) =>
          (state.pendingPrompt! as SelectFromRevealedPrompt)
              .eligibleInstanceIds;
      expect(eligible(asked), containsAll(['t_giant', 't_luck', 'p1_d0']));
      expect(eligible(asked), isNot(contains('t_bomb')));
      var next = picked(asked, 't_giant');
      next = picked(next, 'p1_d3');
      expect(eligible(next), ['t_luck']);
      next = picked(next, 't_luck');
      expect(
        idsOf(next.p1.characters),
        unorderedEquals(['rally', 't_giant', 'p1_d3', 't_luck']),
      );
      expect(idsOf(next.p1.trash), ['t_bomb']);
      expect(next.p1.deck, hasLength(19));
      expect(next.p1.hand, isEmpty);
    });

    test('leaves the trash alone if nothing is taken', () {
      final next = _match.act(
        _match.use(_match.state(mine: ['RALLY'], trash: ['GIANT']), 'rally'),
        const SelectRevealedCardAction(),
      );
      expect(idsOf(next.p1.trash), ['t_giant']);
      expect(next.p1.deck, hasLength(20));
      // They were only looked at there, so they have not gone anywhere.
      final log = [for (final entry in next.log) entry.fullMessage];
      expect(log, contains(startsWith('P1 looked at PLAIN (PLAIN)')));
      expect(log, isNot(contains(contains('Trash'))));
    });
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
    refuses([_by('atEndOfBattle', drawOne)]);
    refuses([
      _by('opponentDoes', [
        {'kind': 'setActive', 'target': itself},
      ]),
    ]);
    refuses([
      {'kind': 'useLifeTrigger', 'target': at('hand', 'opponent')},
    ]);
    refuses([
      {'kind': 'searchDeck', 'filter': at('deckTop'), 'orTrash': true},
    ]);
    refuses([
      {'kind': 'detachEnergy', 'amount': 1},
    ]);
    refuses(drawOne, {
      'costs': [
        {'kind': 'detachEnergy', 'amount': 1},
        {'kind': 'trashSelf'},
      ],
    });
    refuses(drawOne, {'trigger': 'onRested', 'orTrigger': 'onRested'});
    refuses(drawOne, {'trigger': 'onRested', 'orBy': 'effect'});
    refuses(drawOne, {'trigger': 'onDamage', 'by': 'opponentCharacter'});
    refuses(drawOne, {'trigger': 'insteadOfDamage', 'watch': at('leader')});
  });
}

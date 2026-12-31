import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

/// Which cards can do nothing at all with a Leader.
void main() {
  final leader = CardDefinition.fromJson(const {
    'id': 'LN01-001',
    'name': 'Marlow',
    'type': 'leader',
    'colors': ['blue', 'black'],
    'power': 5000,
    'life': 4,
    'attributes': ['slash'],
    'traits': ['Harbor Watch', 'Old Guard'],
  });

  Map<String, Object?> mine(Map<String, Object?> limits) => {
    'owner': 'self',
    'zone': 'leader',
    ...limits,
  };
  Map<String, Object?> ifLeader(Map<String, Object?> limits) => {
    'kind': 'matching',
    'filter': mine(limits),
  };
  const draw = {'kind': 'draw', 'count': 1};
  const other = {'requiredTrait': 'Reef Clan'};
  const same = {'requiredTrait': 'Harbor Watch'};

  bool isDead(
    List<Map<String, Object?>> abilities, {
    String type = 'character',
    Map<String, Object?> more = const {},
  }) => isDeadWith(
    CardDefinition.fromJson({
      'id': 'LN01-002',
      'name': 'Card',
      'type': type,
      'colors': ['blue'],
      'cost': 1,
      if (type == 'character') 'power': 1000,
      'abilities': [
        for (final (index, ability) in abilities.indexed)
          {'id': 'a$index', 'trigger': 'onPlay', ...ability},
      ],
      ...more,
    }),
    leader,
  );

  bool isDeadIf(Map<String, Object?> condition) => isDead([
    {
      'conditions': [condition],
      'effects': [draw],
    },
  ]);

  test('a card is dead if its only effect asks for another Leader', () {
    for (final (limits, fits) in [
      (other, false),
      (same, true),
      ({'traitContains': 'Guard'}, true),
      ({'traitContains': 'Clan'}, false),
      (
        {
          'anyTraits': ['Reef Clan', 'Old Guard'],
        },
        true,
      ),
      (
        {
          'names': ['Marlow'],
        },
        true,
      ),
      (
        {
          'names': ['Sable'],
        },
        false,
      ),
      ({'requiredColor': 'black'}, true),
      ({'requiredColor': 'red'}, false),
      ({'multicolored': true}, true),
      ({'requiredAttribute': 'slash'}, true),
      ({'requiredAttribute': 'strike'}, false),
      (
        {
          'anyOf': [
            other,
            {
              'names': ['Marlow'],
            },
          ],
        },
        true,
      ),
      (
        {
          'anyOf': [
            other,
            {
              'names': ['Sable'],
            },
          ],
        },
        false,
      ),
    ]) {
      expect(isDeadIf(ifLeader(limits)), !fits, reason: '$limits');
    }
  });

  test('the power and the printed Counter of a Character are no effects', () {
    expect(
      isDead(
        [
          {
            'conditions': [ifLeader(other)],
            'effects': [draw],
          },
        ],
        more: {'counter': 1000},
      ),
      isTrue,
    );
  });

  test('what can change in a match is possible', () {
    expect(isDeadIf(ifLeader({'minPower': 9000})), isFalse);
    expect(isDeadIf(ifLeader({'mustBeActive': true})), isFalse);
    // Any card in play, and the Leader of the opponent.
    expect(isDeadIf({'kind': 'controlsTrait', 'trait': 'Reef Clan'}), isFalse);
    expect(
      isDeadIf({
        'kind': 'matching',
        'filter': {...mine(other), 'zone': 'leaderOrCharacter'},
      }),
      isFalse,
    );
    expect(
      isDeadIf({
        'kind': 'matching',
        'filter': {...mine(other), 'owner': 'opponent'},
      }),
      isFalse,
    );
    // Asks for a Leader who is not one of them.
    expect(isDeadIf({...ifLeader(other), 'max': 0}), isFalse);
  });

  test('one of several conditions is enough if the text says "or"', () {
    const hand = {'kind': 'handAtMost', 'count': 3};
    expect(
      isDeadIf({
        'kind': 'anyOf',
        'conditions': [ifLeader(other), hand],
      }),
      isFalse,
    );
    expect(
      isDead([
        {
          'conditions': [hand, ifLeader(other)],
          'effects': [draw],
        },
      ]),
      isTrue,
    );
  });

  group('a card with a part that works is not dead:', () {
    final blocked = {
      'conditions': [ifLeader(other)],
      'effects': [draw],
    };

    test('another ability', () {
      expect(isDead([blocked, blocked]), isTrue);
      final counter = {
        'trigger': 'counter',
        'effects': [
          {
            'kind': 'modifyPower',
            'target': mine(const {}),
            'delta': 3000,
            'duration': 'thisBattle',
          },
        ],
      };
      expect(isDead([blocked, counter], type: 'event'), isFalse);
      expect(
        isDead([
          blocked,
          {
            'trigger': 'insteadOfKo',
            'costs': [
              {'kind': 'trashFromHand', 'count': 1},
            ],
            'effects': <Object?>[],
          },
        ]),
        isFalse,
      );
    });

    test('a keyword', () {
      expect(
        isDead(
          [blocked],
          more: {
            'keywords': ['blocker'],
          },
        ),
        isFalse,
      );
    });

    test('something that its script leaves out', () {
      expect(isDead([blocked], more: {'unfinished': true}), isFalse);
    });

    test('a life trigger, unless it only repeats what is blocked', () {
      Map<String, Object?> trigger(Map<String, Object?> effect) => {
        'trigger': 'lifeTrigger',
        'effects': [effect],
      };
      expect(isDead([blocked, trigger(draw)], type: 'event'), isFalse);
      const again = {'kind': 'useAbility', 'trigger': 'onPlay'};
      expect(isDead([blocked, trigger(again)], type: 'event'), isTrue);
      expect(
        isDead([
          {
            'effects': [draw],
          },
          trigger(again),
        ], type: 'event'),
        isFalse,
      );
    });

    test('but another name is no such part', () {
      final named = {
        'trigger': 'continuous',
        'effects': [
          {
            'kind': 'alsoNamed',
            'names': ['Sable'],
          },
        ],
      };
      expect(isDead([blocked, named]), isTrue);
      expect(isDead([named]), isFalse);
    });

    test('nothing at all', () {
      expect(isDead(const []), isFalse);
    });
  });

  test('effects and costs can need another Leader, too', () {
    Map<String, Object?> power(Map<String, Object?> limits) => {
      'kind': 'modifyPower',
      'target': mine(limits),
      'delta': 1000,
      'duration': 'thisTurn',
    };
    bool does(List<Map<String, Object?>> effects) => !isDead([
      {'effects': effects},
    ]);
    Map<String, Object?> when(
      Map<String, Object?> limits, {
      List<Object?> otherwise = const [],
    }) => {
      'kind': 'conditional',
      'conditions': [ifLeader(limits)],
      'effects': [draw],
      if (otherwise.isNotEmpty) 'otherwise': otherwise,
    };
    Map<String, Object?> either(List<Map<String, Object?>> effects) => {
      'kind': 'chooseOne',
      'options': [
        for (final (index, effect) in effects.indexed)
          {
            'label': 'Option $index',
            'effects': [effect],
          },
      ],
    };
    expect(does([power(other)]), isFalse);
    expect(does([power(same)]), isTrue);
    expect(does([power(other), draw]), isTrue);
    expect(does([when(other)]), isFalse);
    expect(does([when(same)]), isTrue);
    expect(
      does([
        when(other, otherwise: [draw]),
      ]),
      isTrue,
    );
    expect(
      does([
        either([power(other), when(other)]),
      ]),
      isFalse,
    );
    expect(
      does([
        either([power(other), draw]),
      ]),
      isTrue,
    );

    bool isPaidBy(Map<String, Object?> limits) => !isDead([
      {
        'costs': [
          {
            'kind': 'restCards',
            'target': {...mine(limits), 'mustBeActive': true},
            'count': 1,
          },
        ],
        'effects': [draw],
      },
    ]);
    expect(isPaidBy(other), isFalse);
    expect(isPaidBy(same), isTrue);
  });
}

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

Map<String, Object?> _give(String kind, Map<String, Object?> more) => {
  'kind': kind,
  'target': at('character', 'self', {
    'names': ['HEIR'],
  }),
  'duration': 'thisTurn',
  ...more,
};

/// On K.O., [id] plays a card that fits [filter] from the trash.
Map<String, Object?> _reviver(String id, Map<String, Object?> filter) => card(
  id,
  effects: [
    {'kind': 'playCard', 'target': at('trash', 'self', filter)},
  ],
  ability: {'trigger': 'onKO'},
  more: {'name': 'HEIR'},
);

final _match = SmallMatch([
  card('SMALL', more: {'cost': 2, 'power': 2000}),
  _reviver('CHEAP', {'maxCost': 2}),
  _reviver('WEAK', {'maxPower': 3000}),
  _reviver('LOW', {'maxBasePower': 3000}),
  _reviver('OPEN', {'withoutKeyword': 'blocker'}),
  _reviver('ANY', {}),
  card('ONCE', effects: drawOne),
  // Everything that an effect can do to a card for a turn.
  card(
    'CHANGER',
    effects: [
      _give('modifyCost', {'delta': -1}),
      _give('modifyPower', {'delta': -1000}),
      _give('setBasePower', {'power': 6000}),
      _give('grantKeyword', {'keyword': 'blocker'}),
      _give('grantKeyword', {'keyword': 'rush'}),
    ],
  ),
  card(
    'STUBBORN',
    more: {
      'name': 'HEIR',
      'keywords': ['notPlayedByEffects'],
    },
  ),
  card(
    'MUTER',
    effects: [
      _give('grantKeyword', {'keyword': 'silenced'}),
    ],
  ),
  card(
    'CALLER',
    effects: [
      {'kind': 'playCard', 'target': at('hand')},
    ],
  ),
  card(
    'SHRINKER',
    effects: [
      _give('modifyPower', {'delta': -3000}),
    ],
  ),
  card(
    'KILLER',
    effects: [
      {
        'kind': 'koTarget',
        'target': at('character', 'self', {'excludeSelf': true}),
      },
    ],
  ),
  card(
    'LIFTER',
    effects: [
      {
        'kind': 'bounceToHand',
        'target': at('character', 'self', {'excludeSelf': true}),
      },
    ],
  ),
]);

/// Uses [first], if any, on [id] and then removes it with [remover].
GameState _removed(String id, String remover, {String? first, String? also}) {
  var next = _match.state(
    mine: [id, remover.toUpperCase(), ?first?.toUpperCase(), ?also],
    trash: ['SMALL', 'SMALL'],
  );
  if (first != null) {
    next = _match.use(next, first);
    while (next.pendingPrompt != null) {
      next = _match.choose(next, [id.toLowerCase()]);
    }
  }
  return _match.choose(_match.use(next, remover), [id.toLowerCase()]);
}

void main() {
  int costOf(GameState state, CardInstance card) =>
      state.effectiveCost(card, _match.catalog);

  group('what an effect did to a card is gone once it has left play', () {
    test('its cost, for what looks into the trash', () {
      final next = _removed('CHEAP', 'killer', first: 'changer');
      expect(_match.choices(next), ['t_small', 't_small2']);
      expect(costOf(next, next.p1.trash.last), 3);
    });

    test('its power', () {
      final next = _removed('WEAK', 'killer', first: 'shrinker');
      expect(_match.choices(next), ['t_small', 't_small2']);
    });

    test('its base power', () {
      final next = _removed('LOW', 'killer', first: 'changer');
      expect(next.p1.trash.last.instanceId, 'low');
      expect(next.basePower(next.p1.trash.last, _match.catalog), 5000);
    });

    test('its keywords', () {
      final next = _removed('OPEN', 'killer', first: 'changer');
      expect(_match.choices(next), ['t_small', 't_small2', 'open']);
    });

    test('its cost in the hand', () {
      final next = _removed('ANY', 'lifter', first: 'changer');
      expect(next.p1.hand.single.instanceId, 'any');
      expect(costOf(next, next.p1.hand.single), 3);
      final played = _match.act(
        next,
        const PlayCardAction(handInstanceId: 'any'),
      );
      expect(played.p1.activeEnergy, 0);
    });

    test('that it lost its own keywords', () {
      final next = _match.use(
        _removed('STUBBORN', 'lifter', first: 'muter', also: 'CALLER'),
        'caller',
      );
      expect(next.pendingPrompt, isNull);
      expect(next.p1.hand.single.instanceId, 'stubborn');
    });

    test('and all of it stays gone when the card comes back', () {
      final next = _match.choose(_removed('ANY', 'killer', first: 'changer'), [
        'any',
      ]);
      final back = next.p1.characters.last;
      expect(back.instanceId, 'any');
      expect(costOf(next, back), 3);
      expect(_match.power(next, 'any'), 5000);
      expect(next.grantedKeywords(back, _match.catalog), isEmpty);
      expect(next.costModifiers, isEmpty);
      expect(next.powerModifiers, isEmpty);
    });
  });

  test('in play it still counts', () {
    var next = _match.state(mine: ['ANY', 'CHANGER']);
    next = _match.use(next, 'changer');
    while (next.pendingPrompt != null) {
      next = _match.choose(next, ['any']);
    }
    expect(costOf(next, next.p1.characters.first), 2);
    expect(_match.power(next, 'any'), 5000);
    expect(
      next.hasKeyword(next.p1.characters.first, .blocker, _match.catalog),
      isTrue,
    );
  });

  test('a card can use its ability again once it is a new one', () {
    final state = _match.state(hand: ['ONCE']);
    final used = state.withBoard(
      .p1,
      state.p1.copyWith(
        hand: [
          state.p1.hand.single.copyWith(usedOncePerTurnAbilityIds: {'a'}),
        ],
      ),
    );
    expect(_match.canUse(_match.play(used, 'once'), 'h_once'), isTrue);
  });
}

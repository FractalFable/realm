import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

const _win = [
  {'kind': 'winMatch'},
];

final SmallMatch _match = SmallMatch([
  // Wins when the opponent blocks while somebody has no Life.
  card(
    'JUDGE',
    effects: _win,
    ability: {
      'trigger': 'onBlockerUsed',
      'watch': at('character', 'opponent'),
      'conditions': [
        {
          'kind': 'anyOf',
          'conditions': [
            for (final owner in ['self', 'opponent'])
              {'kind': 'count', 'of': 'life', 'owner': owner, 'max': 0},
          ],
        },
      ],
    },
  ),
  // Has to trash a card first.
  card(
    'SLOWJUDGE',
    effects: [
      {
        'kind': 'moveCards',
        'target': at('hand'),
        'to': 'trash',
        'minTargets': 1,
      },
      ..._win,
    ],
    ability: {'trigger': 'onBlockerUsed', 'watch': at('character', 'opponent')},
  ),
  card(
    'WALL',
    more: {
      'power': 9000,
      'keywords': ['blocker'],
    },
  ),
  // Loses a Life when it blocks.
  card(
    'MARTYR',
    effects: [
      {'kind': 'trashTopLife', 'targetOwner': 'self', 'count': 1},
    ],
    ability: {'trigger': 'onBlock'},
    more: {
      'power': 9000,
      'keywords': ['blocker'],
    },
  ),
  // Gets a Life when it blocks.
  card(
    'HEALER',
    effects: [
      {'kind': 'recoverLife', 'count': 1},
    ],
    ability: {'trigger': 'onBlock'},
    more: {
      'power': 9000,
      'keywords': ['blocker'],
    },
  ),
  card(
    'ORACLE',
    effects: [..._win, ...drawOne],
    ability: {
      'optional': true,
      'costs': [
        {'kind': 'trashFromHand', 'count': 1},
      ],
    },
  ),
]);

void main() {
  GameState attacked({
    List<String>? life,
    List<String>? theirLife,
    String wall = 'WALL',
  }) => _match.attack(
    _match.state(
      mine: ['JUDGE', 'PLAIN'],
      theirs: [wall],
      life: life,
      theirLife: theirLife,
    ),
    'plain',
    'p2_leader',
  );
  GameState blocked(GameState state, [String id = 'wall']) =>
      _match.act(state, DeclareBlockerAction(blockerInstanceId: id));

  test('a card wins the match when what it needs is there', () {
    for (final won in [
      blocked(attacked(life: [])),
      blocked(attacked(theirLife: [])),
    ]) {
      expect((won.winner, won.endReason), (PlayerSeat.p1, EndReason.effect));
      expect(won.battle, isNull);
      expect(won.log.last.message, contains('JUDGE (JUDGE)'));
    }
    expect(blocked(attacked()).isGameOver, isFalse);
    expect(_match.letThrough(attacked(life: [])).isGameOver, isFalse);
  });

  test('only what is there when the Blocker is used counts', () {
    final next = blocked(
      attacked(wall: 'MARTYR', theirLife: ['PLAIN']),
      'martyr',
    );
    expect(next.p2.life, isEmpty);
    expect(next.isGameOver, isFalse);
    final healed = blocked(attacked(wall: 'HEALER', theirLife: []), 'healer');
    expect(healed.endReason, EndReason.effect);
  });

  test('nothing happens after it', () {
    final next = _match.use(
      _match.state(mine: ['ORACLE'], hand: ['PLAIN']),
      'oracle',
    );
    expect(next.endReason, EndReason.effect);
    expect(next.p1.hand, isEmpty);
    expect(next.pendingPrompt, isNull);
  });

  test('the bots take a win, and do not give one away', () {
    final bot = SoloBot(_match.catalog);
    String? blocker(GameAction action) =>
        (action as DeclareBlockerAction).blockerInstanceId;
    final state = attacked(theirLife: []);
    for (final difficulty in BotDifficulty.values) {
      for (final sequence in [1, 2]) {
        final action = SoloBot(
          _match.catalog,
          difficulty: difficulty,
        ).chooseAction(state.copyWith(sequence: sequence), .p2);
        expect(blocker(action), isNull, reason: '$difficulty $sequence');
      }
    }
    final legal = _match.engine.legalActions(state, .p2);
    expect(legal.map(blocker), contains('wall'));
    expect(bot.withoutWaste(legal, state, .p2).map(blocker), [null]);
    // Also if the winner still has to choose the only card there is.
    final slow = _match.attack(
      _match.state(
        mine: ['SLOWJUDGE', 'PLAIN'],
        theirs: ['WALL'],
        hand: ['PLAIN'],
      ),
      'plain',
      'p2_leader',
    );
    for (final choosers in const <Set<PlayerSeat>>[
      {},
      {.p1},
    ]) {
      final asked = slow.copyWith(choosers: choosers);
      expect(bot.withoutWaste(legal, asked, .p2).map(blocker), [null]);
    }
    final early = attacked(theirLife: ['PLAIN']);
    expect(blocker(bot.chooseAction(early, .p2)), 'wall');
    final ready = _match.state(mine: ['ORACLE'], hand: ['PLAIN']);
    expect(bot.chooseAction(ready, .p1), isA<ActivateAbilityAction>());
  });
}

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

/// Counter Events that give power to some cards only.
void main() {
  Map<String, Object?> counter(String id, Map<String, Object?> target) => card(
    id,
    ability: {'trigger': 'counter'},
    effects: [
      {
        'kind': 'modifyPower',
        'target': target,
        'delta': 2000,
        'duration': 'thisBattle',
      },
    ],
    more: {'type': 'event', 'cost': 0, 'power': null},
  );
  final match = SmallMatch([
    counter(
      'SPARK',
      at('leaderOrCharacter', 'self', {
        'names': ['LEAD'],
      }),
    ),
    counter('CROWN', at('leader')),
    counter('GUARD', at('character')),
    card('HELP', more: {'counter': 1000}),
    card('TWIN', more: {'name': 'LEAD'}),
    card(
      'SLY',
      more: {
        'keywords': ['evasive'],
      },
    ),
    card(
      'WALL',
      more: {
        'keywords': ['blocker'],
      },
    ),
    for (final (id, trigger) in [
      ('ALARM', 'onOpponentAttack'),
      ('HORN', 'whenAttacking'),
    ])
      card(
        id,
        ability: {'trigger': trigger},
        effects: [
          {
            'kind': 'modifyPower',
            'target': at('leaderOrCharacter'),
            'delta': 1000,
            'duration': 'thisBattle',
          },
        ],
      ),
    card('BIG', more: {'power': 7000}),
  ]);
  final bot = SoloBot(match.catalog, difficulty: .planning);

  /// The other player is to counter, after BIG attacks [target].
  GameState attacked(String target, List<String> hand) {
    final ready = match.rested(
      match.state(mine: ['BIG'], theirs: ['PLAIN', 'TWIN'], theirHand: hand),
      target,
    );
    var state = match.attack(ready, 'big', target);
    if (state.battle!.step == .block) {
      state = match.act(state, const DeclareBlockerAction());
    }
    expect(state.battle!.step, BattleStep.counter);
    return state;
  }

  List<GameAction> useful(GameState state) =>
      bot.withoutWaste(match.engine.legalActions(state, .p2), state, .p2);

  /// The cards that a bot thinks about using.
  Set<String> counters(GameState state) => {
    for (final action in useful(state).whereType<PlayCounterCardAction>())
      action.handInstanceId,
  };

  test('no bot counters with an Event that cannot help the attacked card', () {
    // BIG has 7000 power, so 5000 needs a bit more than one Event.
    const hand = ['SPARK', 'HELP'];
    expect(counters(attacked('p2_leader', hand)), {'h_spark', 'h_help'});
    expect(counters(attacked('twin', hand)), {'h_spark', 'h_help'});
    expect(counters(attacked('plain', hand)), isEmpty);
    expect(counters(attacked('plain', ['CROWN', 'HELP'])), isEmpty);
    expect(counters(attacked('p2_leader', ['GUARD', 'HELP'])), isEmpty);

    // Others can stop it, which is no reason to add this one.
    expect(counters(attacked('plain', ['SPARK', 'HELP', 'HELP', 'HELP'])), {
      'h_help',
      'h_help2',
      'h_help3',
    });

    for (final level in BotDifficulty.values) {
      expect(
        SoloBot(
          match.catalog,
          difficulty: level,
        ).chooseAction(attacked('plain', ['SPARK', 'SPARK']), .p2),
        isA<PassCounterStepAction>(),
        reason: level.name,
      );
    }
  });

  test('a bot may stop when the rest of its hand cannot save the card', () {
    final state = match.act(
      attacked('plain', ['HELP', 'SPARK', 'SPARK']),
      const PlayCounterCardAction(handInstanceId: 'h_help'),
    );
    expect(useful(state), [isA<PassCounterStepAction>()]);
  });

  test('a bot gives power for a battle only to a card that fights in it', () {
    final state = match.act(
      attacked('p2_leader', ['SPARK', 'HELP']),
      const PlayCounterCardAction(handInstanceId: 'h_spark'),
    );
    expect(match.choices(state), containsAll(['p2_leader', 'twin']));
    expect(
      useful(state)
          .whereType<SelectTargetsAction>()
          .expand((action) => action.targetInstanceIds),
      ['p2_leader'],
    );
  });

  test('a bot may give power for a battle to a card that can still block', () {
    final state = match.attack(
      match.state(mine: ['BIG'], theirs: ['ALARM', 'WALL', 'PLAIN']),
      'big',
      'p2_leader',
    );
    expect(match.choices(state), containsAll(['wall', 'plain']));
    final kept = useful(state)
        .whereType<SelectTargetsAction>()
        .expand((action) => action.targetInstanceIds);
    expect(kept, containsAll(['p2_leader', 'wall']));
    expect(kept, isNot(contains('plain')));

    // Nothing blocks this one.
    final sly = match.attack(
      match.state(mine: ['SLY'], theirs: ['ALARM', 'WALL']),
      'sly',
      'p2_leader',
    );
    expect(match.choices(sly), contains('wall'));
    expect(
      useful(sly)
          .whereType<SelectTargetsAction>()
          .expand((action) => action.targetInstanceIds),
      ['p2_leader'],
    );

    // The attacker's own Blocker has nothing to block.
    final own = match.attack(
      match.state(mine: ['HORN', 'WALL']),
      'horn',
      'p2_leader',
    );
    expect(match.choices(own), containsAll(['horn', 'wall']));
    expect(
      bot
          .withoutWaste(match.engine.legalActions(own, .p1), own, .p1)
          .whereType<SelectTargetsAction>()
          .expand((action) => action.targetInstanceIds),
      ['horn'],
    );
  });
}

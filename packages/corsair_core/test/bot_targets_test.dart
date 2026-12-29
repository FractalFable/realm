import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

/// What a bot without rules of thumb may choose when it can take several.
void main() {
  final many = [for (var i = 0; i < 20; i++) 'C$i'];
  Map<String, Object?> back(String id, Map<String, Object?> more) => card(
    id,
    effects: [
      {'kind': 'moveCards', 'to': 'deckBottom', 'target': at('trash'), ...more},
    ],
  );

  final match = SmallMatch([
    card(
      'WEAKEN',
      effects: [
        {
          'kind': 'modifyPower',
          'delta': -1000,
          'duration': 'thisTurn',
          'target': at('character', 'opponent'),
          'maxTargets': 2,
        },
      ],
    ),
    card(
      'STRIKE',
      effects: [
        {
          'kind': 'koTarget',
          'target': at('character', 'opponent', {'maxTotalCost': 6}),
          'maxTargets': 3,
        },
      ],
    ),
    back('PAIR', {'minTargets': 2, 'maxTargets': 2}),
    back('LIGHT', {
      'minTargets': 0,
      'maxTargets': 50,
      'target': at('trash', 'self', {'maxTotalPower': 10000}),
    }),
    back('ANY', {'minTargets': 0, 'maxTargets': 50}),
    back('FIVE', {'minTargets': 5, 'maxTargets': 5}),
    for (final id in many) card(id),
  ]);

  List<List<String>> choicesIn(GameState state) => [
    for (final action in PlanningBot.freeMoves(
      match.engine.legalActions(state, .p1),
      state,
      match.catalog,
    ))
      (action as SelectTargetsAction).targetInstanceIds,
  ];

  test('may take none, one, or as many as the card says', () {
    final state = match.use(
      match.state(mine: ['WEAKEN'], theirs: ['C0', 'C1', 'C2']),
      'weaken',
    );
    expect(choicesIn(state), [
      <String>[],
      ['c0'],
      ['c1'],
      ['c2'],
      ['c0', 'c1'],
      ['c0', 'c2'],
      ['c1', 'c2'],
    ]);
    final both = match.choose(state, choicesIn(state).last);
    expect(match.power(both, 'c1'), 4000);
    expect(match.power(both, 'c2'), 4000);
    expect(match.power(both, 'c0'), 5000);
  });

  test('its network says how many it takes', () {
    final state = match.use(
      match.state(mine: ['WEAKEN'], theirs: ['C0', 'C1', 'C2']),
      'weaken',
    );
    int taken(double liking) {
      final network = BotNetwork.untrained({'WEAKEN'}, first: 8, second: 4);
      final layout = network.layout;
      network.values[layout.moveRow(MoveFeature.chooseTheirs.index) +
              layout.second] =
          liking;
      final bot = PlanningBot(
        match.catalog,
        effort: const PlanningEffort(guesses: 1),
        weights: PlanningWeights(network: network, isFree: true),
      );
      return (bot.chooseAction(
        state,
        .p1,
      ) as SelectTargetsAction).targetInstanceIds.length;
    }

    expect(taken(500), 2);
    expect(taken(-500), 0);
  });

  test('takes only what fits together', () {
    final state = match.use(
      match.state(mine: ['STRIKE'], theirs: ['C0', 'C1', 'C2']),
      'strike',
    );
    final choices = choicesIn(state);
    expect(choices, hasLength(1 + 3 + 3));
    for (final ids in choices) {
      match.choose(state, ids);
    }
  });

  test('sees every pair that it can pay with, and copies only once', () {
    final state = match.use(
      match.state(
        mine: ['PAIR'],
        trash: [...many.take(7), 'PLAIN', 'PLAIN', 'PLAIN'],
      ),
      'pair',
    );
    // 7 other cards and a copy make 28 pairs, and two copies one more.
    expect(match.engine.legalActions(state, .p1), hasLength(12));
    final choices = choicesIn(state);
    expect(choices, hasLength(29));
    for (final ids in choices) {
      match.choose(state, ids);
    }
  });

  test('does not think for long when only a few of many cards fit', () {
    final state = match.use(
      match.state(mine: ['LIGHT'], trash: [...many, 'PLAIN']),
      'light',
    );
    final choices = choicesIn(state);
    expect(choices.where((ids) => ids.length == 2), isNotEmpty);
    expect(choices.where((ids) => ids.length > 2), isEmpty);
    for (final ids in choices) {
      match.choose(state, ids);
    }
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('sees a part of very many choices, with every card in it', () {
    for (final (id, trash) in [
      ('FIVE', many),
      ('ANY', [...many.take(12), 'PLAIN', 'PLAIN']),
    ]) {
      final state = match.use(
        match.state(mine: [id], trash: trash),
        id.toLowerCase(),
      );
      final choices = choicesIn(state);
      expect(choices.length, inInclusiveRange(500, 1100), reason: id);
      expect(
        {for (final ids in choices) ...ids},
        hasLength(trash.length),
        reason: id,
      );
      // Both copies are the same card. Without others, `distinctMoves` sees to
      // that.
      final several = choices.where((ids) => ids.length > 1);
      String nameOf(List<String> ids) => ([
        for (final id in ids) id.replaceAll('plain2', 'plain'),
      ]..sort()).join(' ');
      expect(
        several.map(nameOf).toSet(),
        hasLength(several.length),
        reason: id,
      );
      expect(choicesIn(state), choices);
    }
  });
}

@Tags(['web'])
library;

import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/src/fast_sums.dart'
    if (dart.library.js_interop) 'package:corsair_core/src/fast_sums_web.dart';
import 'package:test/test.dart';

/// A browser has its own version of `FastSums`, so check.sh runs this file in
/// Node.js, too.
void main() {
  final catalog = buildDefaultCorsairCatalog();
  final decks = [buildStarterDeck(.red), buildStarterDeck(.blue)];
  final cards = {
    for (final deck in decks) ...[
      deck.leaderId,
      for (final entry in deck.mainDeck) entry.cardId,
    ],
  };

  // Each choice of a match between two simple bots.
  final choices = <(GameState, PlayerSeat, List<GameAction>)>[];
  setUpAll(() {
    final engine = GameEngine(catalog);
    final simple = SoloBot(catalog);
    var state = engine
        .createMatch(
          matchId: 'm',
          p1Deck: decks[0],
          p2Deck: decks[1],
          seed: simulationSeed(8, 1),
        )
        .valueOrNull!;
    while (!state.isGameOver) {
      final seat =
          state.pendingPrompt?.player ??
          state.battle?.defenderSeat ??
          state.activePlayer;
      final legal = engine.legalActions(state, seat);
      final usual = simple.chooseFrom(legal, state, seat);
      final moves = PlanningBot.distinctMoves(state, seat, legal, usual);
      if (moves.length > 1) {
        choices.add((state, seat, moves));
      }
      state = engine.applyAction(state, seat, usual).valueOrNull!;
    }
  });

  // The fast way adds up shorter numbers.
  Matcher same(List<double> numbers) => pairwiseCompare<double, double>(
    numbers,
    (a, b) => (a - b).abs() < .0001 * (1 + a.abs()),
    'about the same as',
  );

  for (final (first, second) in [(20, 12), (16, 8), (64, 40), (1536, 384)]) {
    test('works out layers of $first and $second as one by one', () {
      final network = BotNetwork.untrained(cards, first: first, second: second);
      final random = math.Random(4);
      for (var i = 0; i < network.values.length; i++) {
        network.values[i] += (random.nextDouble() - .5) * .2;
      }
      // Only these sizes have a fast way.
      expect(FastSums.of(network), first % 8 == 0 ? isNotNull : isNull);
      final slow = NetworkRun(network);
      final fast = NetworkRun(network, isFixed: true);

      for (final (state, seat, moves) in choices) {
        final input = NetworkInput(network, catalog)
          ..readState(state, seat, seesAll: true)
          ..readMoves(state, seat, moves, moves.first);
        slow.readState(input);
        fast.readState(input);
        expect(fast.firstSums, same(slow.firstSums));
        expect(fast.secondSums, same(slow.secondSums));
        expect([fast.leadOf(input)], same([slow.leadOf(input)]));
        expect(fast.scoresOf(input), same(slow.scoresOf(input)));
      }
      expect(choices, isNotEmpty);
      expect(slow.secondSums, contains(0));
    });
  }
}

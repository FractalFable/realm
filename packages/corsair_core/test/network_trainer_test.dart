import 'dart:math' as math;
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final decks = [buildStarterDeck(.red), buildStarterDeck(.blue)];
  final cards = {
    for (final deck in decks) ...[
      deck.leaderId,
      for (final entry in deck.mainDeck) entry.cardId,
    ],
  };

  /// One whose numbers are all in use.
  BotNetwork random(int seed) {
    final network = BotNetwork.untrained(cards, seed: seed);
    final random = math.Random(seed);
    for (var i = network.layout.valueAt; i < network.values.length; i++) {
      network.values[i] += (random.nextDouble() - .5) * .2;
    }
    return network;
  }

  PlanningBot botWith(BotNetwork? network) => PlanningBot(
    catalog,
    effort: const PlanningEffort(guesses: 1, moves: 5),
    weights: PlanningWeights(network: network),
  );

  PracticeMatch play(int seed, {BotNetwork? network}) => PracticeMatch.play(
    catalog,
    first: decks[0],
    second: decks[1],
    seed: seed,
    firstBot: botWith(network),
    secondBot: botWith(network),
  );

  final match = play(5);

  /// Everything there is to learn from [match].
  ({
    List<GameState> turns,
    List<(GameState, PlayerSeat, List<GameAction>, List<double>)> choices,
  })
  replayed(PracticeMatch match) {
    final turns = <GameState>[];
    final choices = <(GameState, PlayerSeat, List<GameAction>, List<double>)>[];
    match.replay(
      catalog,
      first: decks[0],
      second: decks[1],
      onTurn: turns.add,
      onDecision: (state, seat, moves, shares) =>
          choices.add((state, seat, moves, shares)),
    );
    return (turns: turns, choices: choices);
  }

  group('a practice match', () {
    test('can be played again from what is kept of it', () {
      final (:turns, :choices) = replayed(match);

      expect(turns, hasLength(greaterThan(3)));
      expect(choices, hasLength(greaterThan(20)));
      expect(match.decisions.length, lessThan(4000));
      for (final (_, _, moves, shares) in choices) {
        expect(shares, hasLength(moves.length));
        expect(shares.reduce((a, b) => a + b), closeTo(1, 1e-9));
      }
    });

    test('refuses to go another way than before', () {
      expect(
        () => match.replay(
          catalog,
          first: decks[1],
          second: decks[0],
          onTurn: (_) {},
          onDecision: (_, _, _, _) {},
        ),
        throwsStateError,
      );
    });

    test('is the same for the same seed', () {
      expect(play(5).decisions, match.decisions);
    });
  });

  group('learning', () {
    /// Compares the slopes with what a tiny change of a number does.
    void checkSlopes(
      BotNetwork network,
      void Function(NetworkLesson lesson) teach,
      double Function(NetworkLesson lesson) missOf,
    ) {
      final lesson = NetworkLesson(network, catalog);
      teach(lesson);
      final slopes = Float32List.fromList(lesson.slopes);
      final random = math.Random(1);
      // Some of every part, and only numbers that take part.
      for (final (from, to) in network.layout.parts) {
        final used = [
          for (var i = from; i < to; i++)
            if (slopes[i].abs() > 1e-3) i,
        ]..shuffle(random);
        for (final i in used.take(12)) {
          double missAt(double value) {
            network.values[i] = value;
            lesson.clear();
            teach(lesson);
            return missOf(lesson);
          }

          final value = network.values[i];
          const step = 1 / 1024;
          final slope =
              (missAt(value + step) - missAt(value - step)) / 2 / step;
          network.values[i] = value;
          expect(
            slope,
            closeTo(slopes[i], .02 + slopes[i].abs() * .05),
            reason: 'number $i',
          );
        }
      }
    }

    test('knows how the winner depends on each number', () {
      final turns = replayed(match).turns;
      checkSlopes(
        random(7),
        (lesson) => turns
            .take(3)
            .forEach((state) => lesson.learnWinner(state, match.winner!)),
        (lesson) => lesson.winnerMiss * 4,
      );
    });

    test('knows how the choices depend on each number', () {
      final choices = replayed(match).choices;
      checkSlopes(random(7), (lesson) {
        for (final (state, seat, moves, shares) in choices.take(12)) {
          lesson.learnChoice(state, seat, moves, shares);
        }
      }, (lesson) => lesson.choiceMiss);
    });

    test('makes the network wrong less often', () {
      final network = BotNetwork.untrained(cards);
      final trainer = NetworkTrainer(network);
      final lesson = NetworkLesson(network, catalog);
      final matches = [for (var seed = 0; seed < 6; seed++) play(seed)];
      (double, double) round() {
        lesson.clear();
        for (final match in matches) {
          lesson.learn(match, first: decks[0], second: decks[1]);
        }
        trainer.step([lesson.slopes], matches.length, pace: .003);
        return (
          lesson.winnerMiss / lesson.turns,
          lesson.choiceMiss / lesson.choices,
        );
      }

      final (winnerBefore, choiceBefore) = round();
      for (var i = 0; i < 40; i++) {
        round();
      }
      final (winnerAfter, choiceAfter) = round();

      expect(winnerAfter, lessThan(winnerBefore * .7));
      expect(choiceAfter, lessThan(choiceBefore * .8));
    });

    test('goes on where an earlier trainer stopped', () {
      final slopes = NetworkLesson(random(7), catalog)
        ..learn(match, first: decks[0], second: decks[1]);
      final whole = NetworkTrainer(random(7))
        ..step([slopes.slopes], 1)
        ..step([slopes.slopes], 1);
      final half = NetworkTrainer(random(7))..step([slopes.slopes], 1);
      final rest = NetworkTrainer(
        half.network.copy(),
        mean: Float32List.fromList(half.mean),
        spread: Float32List.fromList(half.spread),
        steps: half.steps,
      )..step([slopes.slopes], 1);

      expect(rest.network.values, whole.network.values);
    });
  });
}

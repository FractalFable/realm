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

    test('shows the same table again', () {
      final match = PracticeMatch.play(
        catalog,
        first: decks[0],
        second: decks[1],
        seed: 9,
        firstBot: botWith(random(3)),
        secondBot: botWith(random(3)),
        curiosity: 0,
      );
      final bot = botWith(random(3));
      final choices = replayed(match).choices;

      // On any other table the bot would not think the same again.
      var compared = 0;
      for (final (state, seat, moves, shares) in choices) {
        final PlannedMove(moves: planned, :scores) = bot.decide(state, seat);
        final best = shares.indexOf(shares.reduce(math.max));
        if (scores.length > 1 && scores[0] - scores[1] > .05) {
          expect(moves[best].toJson(), planned.first.toJson());
          // The share of the second one says how far it is behind.
          final second = moves.indexWhere(
            (move) => '${move.toJson()}' == '${planned[1].toJson()}',
          );
          expect(
            shares[second] / shares[best],
            closeTo(math.exp(scores[1] - scores[0]), .02),
          );
          compared++;
        }
      }
      expect(compared, greaterThan(10));
    });

    test('has every move that the bot chooses, with any deck', () {
      final all = [
        for (final color in CardColor.values) buildStarterDeck(color),
      ];
      for (var i = 0; i < 24; i++) {
        final first = all[i % all.length];
        final second = all[(i * 5 + 1) % all.length];
        final match = PracticeMatch.play(
          catalog,
          first: first,
          second: second,
          seed: i,
          firstBot: botWith(random(i)),
          secondBot: botWith(null),
          curiosity: .5,
        );
        var choices = 0;
        match.replay(
          catalog,
          first: first,
          second: second,
          onTurn: (_) {},
          onDecision: (_, _, _, _) => choices++,
        );
        expect(choices, greaterThan(10));
      }
    });

    test('refuses damaged records', () {
      final bytes = match.decisions;
      for (final broken in [
        bytes.sublist(0, bytes.length - 1),
        bytes.sublist(0, bytes.length ~/ 2),
        Uint8List.fromList([...bytes, 0]),
        Uint8List.fromList([255, ...bytes.skip(1)]),
        // The first decision without any move that was compared.
        Uint8List.fromList([bytes[0], 0, ...bytes.skip(2 + 2 * bytes[1])]),
      ]) {
        expect(
          () => replayed(
            PracticeMatch(
              seed: match.seed,
              winner: match.winner,
              decisions: broken,
            ),
          ),
          throwsStateError,
        );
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
          const step = 1 / 4096;
          final slope =
              (missAt(value + step) - missAt(value - step)) / 2 / step;
          network.values[i] = value;
          expect(
            slope,
            closeTo(slopes[i], .002 + slopes[i].abs() * .02),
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

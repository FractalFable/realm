import 'dart:convert';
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

  // The start of each turn, and each choice with what the simple bot does
  // first.
  final turns = <GameState>[];
  final choices = <(GameState, PlayerSeat, List<GameAction>)>[];
  setUpAll(() {
    final engine = GameEngine(catalog);
    final simple = SoloBot(catalog);
    for (var seed = 1; seed <= 3; seed++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: decks[0],
            p2Deck: decks[1],
            seed: simulationSeed(8, seed),
          )
          .valueOrNull!;
      var turn = 1;
      while (!state.isGameOver) {
        if (state.pendingPrompt == null && state.turnNumber > turn) {
          turn = state.turnNumber;
          turns.add(state);
        }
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
    }
  });

  Float64List scoresOf(
    BotNetwork network,
    GameState state,
    PlayerSeat seat,
    List<GameAction> moves,
  ) {
    final input = NetworkInput(network, catalog)
      ..readState(state, seat, seesAll: false)
      ..readMoves(state, seat, moves, moves.first);
    return (NetworkRun(network)..readState(input)).scoresOf(input);
  }

  double leadOf(BotNetwork network, GameState state) {
    final input = NetworkInput(network, catalog)
      ..readState(state, state.activePlayer, seesAll: true);
    return (NetworkRun(network)..readState(input)).leadOf(input);
  }

  test('starts with what the simple bot would do', () {
    final network = BotNetwork.untrained(cards);

    for (final (state, seat, moves) in choices) {
      final scores = scoresOf(network, state, seat, moves);
      expect(scores.skip(1), everyElement(lessThan(scores.first)));
    }
  });

  test('survives being written and read', () {
    final network = random(3);

    final read = PlanningWeights.fromJson(
      jsonDecode(jsonEncode(PlanningWeights(network: network).toJson()))
          as Map<String, Object?>,
    ).network!;

    expect(read.cards, network.cards);
    for (final state in turns) {
      expect(leadOf(read, state), closeTo(leadOf(network, state), .01));
    }
  });

  test('refuses a damaged file', () {
    final json = random(3).toJson();
    for (final broken in [
      {...json, 'values': 'AAAA'},
      {...json, 'values': '!'},
      {...json, 'version': 99},
      {
        ...json,
        'cards': [cards.first, ...cards.skip(2), cards.first],
      },
      {
        ...json,
        'sizes': [0, 1, 1, 1, 1],
      },
      {
        ...json,
        'sizes': [1, 1],
      },
      {...json, 'cards': cards.skip(1).toList()},
    ]) {
      expect(() => BotNetwork.fromJson(broken), throwsArgumentError);
    }
  });

  test('is not written if a number got lost', () {
    final network = random(3);
    network.values[5] = double.nan;

    expect(network.toJson, throwsStateError);
  });

  test('thinks the same after it got to know more cards', () {
    final network = random(3);
    final more = network.knowing(['AAA-001', 'ZZZ-001']);

    expect(more.cards.length, network.cards.length + 2);
    for (final state in turns) {
      expect(leadOf(more, state), closeTo(leadOf(network, state), 1e-6));
    }
    for (final (state, seat, moves) in choices) {
      final before = scoresOf(network, state, seat, moves);
      final after = scoresOf(more, state, seat, moves);
      for (var i = 0; i < before.length; i++) {
        expect(after[i], closeTo(before[i], 1e-6));
      }
    }
  });

  test('scores moves without the cards that the other player hides', () {
    final network = random(3);

    for (final (state, seat, moves) in choices) {
      final other = state.boardOf(seat.opponent);
      final hidden = state.withBoard(
        seat.opponent,
        other.copyWith(
          hand: [
            for (final card in other.hand)
              CardInstance(
                instanceId: card.instanceId,
                cardId: decks[0].mainDeck.first.cardId,
              ),
          ],
        ),
      );
      expect(
        scoresOf(network, hidden, seat, moves),
        scoresOf(network, state, seat, moves),
      );
    }
  });

  test('guides a bot that plays legal moves, always the same', () {
    final engine = GameEngine(catalog);
    final bot = PlanningBot(
      catalog,
      effort: const PlanningEffort(guesses: 2, moves: 4),
      weights: PlanningWeights(network: random(3)),
    );
    final simple = SoloBot(catalog);
    for (final (state, seat, _) in choices.take(40)) {
      if (state.pendingPrompt is ChooseTurnOrderPrompt) {
        continue;
      }
      final planned = bot.decide(state, seat);

      final legal = engine.legalActions(state, seat);
      final useful = simple.withoutWaste(legal, state, seat);
      final tried =
          state.pendingPrompt == null &&
              state.battle == null &&
              simple.chooseLethal(state, seat, useful) != null
          ? 1
          : PlanningBot.distinctMoves(
              state,
              seat,
              useful,
              simple.chooseFrom(useful, state, seat),
            ).length;
      expect(planned.moves, hasLength(math.min(4, tried)));
      expect(planned.scores.first, planned.scores.reduce(math.max));
      expect(
        engine.applyAction(state, seat, planned.action).valueOrNull,
        isNotNull,
      );
      expect(bot.chooseAction(state, seat).toJson(), planned.action.toJson());
    }
  });

  test('can leave judging the table to a second one', () {
    PlanningBot botOf(PlanningWeights weights) => PlanningBot(
      catalog,
      effort: const PlanningEffort(guesses: 1, moves: 4),
      weights: PlanningWeights.fromJson(
        jsonDecode(jsonEncode(weights.toJson())) as Map<String, Object?>,
      ),
    );
    final alone = botOf(PlanningWeights(network: random(3)));
    final same = botOf(PlanningWeights(network: random(3), judge: random(3)));
    final other = botOf(PlanningWeights(network: random(3), judge: random(4)));
    var judged = 0;
    for (final (state, seat, _) in choices.take(40)) {
      final planned = alone.decide(state, seat);
      final again = same.decide(state, seat);
      expect(again.action.toJson(), planned.action.toJson());
      expect(again.chances, planned.chances);

      final others = other.decide(state, seat);
      Set<String> namesOf(PlannedMove move) => {
        for (final move in move.moves) jsonEncode(move.toJson()),
      };
      expect(namesOf(others), namesOf(planned));
      if (others.chances.toString() != planned.chances.toString()) {
        judged++;
      }
    }
    expect(judged, greaterThan(20));
  });

  group('a second network that judges', () {
    const effort = PlanningEffort(guesses: 1, moves: 4);

    test('has no say in the moves of its look ahead', () {
      final judge = random(4);
      final twin = judge.copy();
      final values = twin.values;
      for (var i = twin.layout.moveAt; i < values.length; i++) {
        values[i] = -3 * values[i];
      }
      final bots = [
        for (final judge in [judge, twin])
          PlanningBot(
            catalog,
            effort: effort,
            weights: PlanningWeights(network: random(3), judge: judge),
          ),
      ];
      for (final (state, seat, moves) in choices.take(40)) {
        // They would like other moves, if anyone asked them.
        expect(
          scoresOf(judge, state, seat, moves),
          isNot(scoresOf(twin, state, seat, moves)),
        );
        final [one, two] = [for (final bot in bots) bot.decide(state, seat)];
        expect(two.action.toJson(), one.action.toJson());
        expect(two.chances, one.chances);
      }
    });

    test('works for a bot that finds its moves by rules', () {
      final rules = PlanningBot(catalog, effort: effort);
      final judged = PlanningBot(
        catalog,
        effort: effort,
        weights: PlanningWeights(judge: random(4)),
      );
      var differs = 0;
      for (final (state, seat, _) in choices.take(40)) {
        final usual = rules.decide(state, seat);
        final other = judged.decide(state, seat);
        expect(
          {for (final move in other.moves) jsonEncode(move.toJson())},
          {for (final move in usual.moves) jsonEncode(move.toJson())},
        );
        if (other.chances.toString() != usual.chances.toString()) {
          differs++;
        }
      }
      expect(differs, greaterThan(20));
    });
  });

  test('changes nothing for a bot without one', () {
    expect(
      const PlanningWeights().toJson(),
      isNot(anyOf(contains('network'), contains('judge'))),
    );
  });
}

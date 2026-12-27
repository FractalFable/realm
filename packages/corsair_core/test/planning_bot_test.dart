import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final decks = [for (final color in CardColor.values) buildStarterDeck(color)];
  PlayerSeat seatOf(GameState state) =>
      state.pendingPrompt?.player ??
      state.battle?.defenderSeat ??
      state.activePlayer;

  /// States of one match in which somebody has something to decide.
  List<GameState> statesOf(int seed) {
    final bot = SoloBot(catalog);
    var state = engine
        .createMatch(
          matchId: 'm',
          p1Deck: decks[seed % decks.length],
          p2Deck: decks[(seed + 1) % decks.length],
          seed: seed,
        )
        .valueOrNull!;
    final states = <GameState>[];
    while (!state.isGameOver) {
      states.add(state);
      final seat = seatOf(state);
      state = engine
          .applyAction(state, seat, bot.chooseAction(state, seat))
          .valueOrNull!;
    }
    return states;
  }

  test('it beats the bot that was the strongest before', () {
    var wins = 0;
    const pairs = 40;
    for (var i = 0; i < pairs; i++) {
      final first = decks[i % decks.length];
      final second = decks[(i + 1 + i ~/ decks.length) % decks.length];
      for (final isFirst in [true, false]) {
        final match = simulateMatch(
          catalog,
          first: first,
          second: second,
          seed: simulationSeed(3, i),
          difficulty: isFirst ? .planning : .tactical,
          secondDifficulty: isFirst ? .tactical : .planning,
        );
        wins += match.winner == (isFirst ? PlayerSeat.p1 : PlayerSeat.p2)
            ? 1
            : 0;
      }
    }
    expect(wins, greaterThan(pairs * 1.2), reason: '$wins of ${pairs * 2}');
  });

  test('it does not use what its player cannot see', () {
    final bot = PlanningBot(catalog);
    var compared = 0;
    for (final state in statesOf(4)) {
      final seat = seatOf(state);
      if (state.pendingPrompt != null) {
        continue;
      }
      // The same cards in other hidden places.
      PlayerBoardState turned(PlayerBoardState board, {required bool isOwn}) {
        final hidden = [
          if (!isOwn) ...board.hand,
          ...board.deck,
          ...board.life,
        ];
        final ids = [for (final card in hidden) card.cardId]..sort();
        var i = 0;
        List<CardInstance> dealt(List<CardInstance> cards) => [
          for (final card in cards)
            CardInstance(instanceId: card.instanceId, cardId: ids[i++]),
        ];
        return board.copyWith(
          hand: isOwn ? null : dealt(board.hand),
          deck: dealt(board.deck),
          life: dealt(board.life),
        );
      }

      if ([...state.p1.life, ...state.p2.life].any((card) => card.faceUp)) {
        continue;
      }
      final other = state.copyWith(
        p1: turned(state.p1, isOwn: seat == .p1),
        p2: turned(state.p2, isOwn: seat == .p2),
      );
      expect(
        bot.chooseAction(other, seat).toJson(),
        bot.chooseAction(state, seat).toJson(),
      );
      compared++;
    }
    expect(compared, greaterThan(10));
  });

  test('it ends the match when it can', () {
    final state = statesOf(
      2,
    ).lastWhere((state) => state.pendingPrompt == null && state.battle == null);
    final seat = state.activePlayer;
    final other = state.boardOf(seat.opponent);
    // One open attack is enough.
    final won = state.withBoard(
      seat.opponent,
      other.copyWith(life: const [], hand: const [], characters: const []),
    );
    final ready = won.withBoard(
      seat,
      won
          .boardOf(seat)
          .copyWith(leader: won.boardOf(seat).leader.copyWith(rested: false)),
    );
    var next = ready;
    final bot = SoloBot(catalog, difficulty: .planning);
    for (
      var i = 0;
      i < 40 && !next.isGameOver && next.turnNumber == ready.turnNumber;
      i++
    ) {
      final actor = seatOf(next);
      next = engine
          .applyAction(next, actor, bot.chooseAction(next, actor))
          .valueOrNull!;
    }
    expect(next.winner, seat);
  });

  group('weights', () {
    final state = statesOf(1).last;

    test('survive JSON, up to the third digit', () {
      final weights = PlanningWeights(
        leaders: {'A-001': PlanningWeights.blank},
        cards: const {'A-002': (hand: .5, play: -.25)},
      );
      final back = PlanningWeights.fromJson(weights.toJson());
      expect(back.toJson(), weights.toJson());
      expect(back.leaders.keys, ['A-001']);
      expect(back.cards['A-002'], (hand: .5, play: -.25));
      expect(
        back.chanceOf(state, .p1, catalog),
        closeTo(weights.chanceOf(state, .p1, catalog), .01),
      );
    });

    test('that nobody knows are refused', () {
      for (final json in [
        {
          'features': {
            'luck': [1, 1],
          },
        },
        {
          'features': {
            'hand': [1],
          },
        },
        {
          'cards': {'A-001': 3},
        },
        {'card': <String, Object?>{}},
      ]) {
        expect(() => PlanningWeights.fromJson(json), throwsArgumentError);
      }
    });

    test('add up to a chance for both players', () {
      const weights = PlanningWeights();
      expect(
        weights.chanceOf(state, .p1, catalog) +
            weights.chanceOf(state, .p2, catalog),
        closeTo(1, 1e-9),
      );
      expect(
        PlanningWeights.blank.chanceOf(state, .p1, catalog),
        closeTo(.5, 1e-9),
      );
    });

    test('of a Leader count only for that Leader', () {
      final id = state.p1.leader.cardId;
      final weights = PlanningWeights(
        now: PlanningWeights.blank.now,
        next: PlanningWeights.blank.next,
        leaders: {id: const PlanningWeights()},
      );
      expect(state.p2.leader.cardId, isNot(id));
      expect(weights.chanceOf(state, .p1, catalog), isNot(closeTo(.5, 1e-9)));
      final only = PlanningWeights(
        now: PlanningWeights.blank.now,
        next: PlanningWeights.blank.next,
        leaders: const {'OTHER': PlanningWeights()},
      );
      expect(only.chanceOf(state, .p1, catalog), closeTo(.5, 1e-9));
    });
  });

  group('the trainer', () {
    final positions = [
      for (var seed = 1; seed <= 80; seed++)
        if (statesOf(seed) case final states)
          for (final (i, state) in states.indexed)
            if (i > 0 &&
                state.pendingPrompt == null &&
                state.turnNumber > states[i - 1].turnNumber)
              TrainingPosition.of(
                state,
                catalog,
                matchup: seed % decks.length * 2 + state.activePlayer.index,
                winner: _winnerOf(engine, catalog, states.last),
              ),
    ];

    double missOf(PlanningWeights weights) {
      double worth(String leader, List<double> has, {required bool isNow}) {
        final own = weights.leaders[leader] ?? weights;
        final values = isNow ? own.now : own.next;
        var sum = 0.0;
        for (var i = 0; i < has.length; i++) {
          sum += has[i] * values[i];
        }
        return sum;
      }

      var wrong = 0;
      for (final p in positions) {
        final lead =
            worth(p.leader, p.own, isNow: true) -
            worth(p.otherLeader, p.other, isNow: false);
        wrong += lead > 0 == p.won ? 0 : 1;
      }
      return wrong / positions.length;
    }

    test('learns to tell who is going to win', () {
      final learned = const BotTrainer().learn(positions);
      expect(missOf(learned), lessThan(.4));
      expect(learned.leaders, hasLength(decks.length));
      // Losing has to do with a lack of Life.
      expect(learned.next.take(3), everyElement(greaterThan(0)));
      expect(learned.toJson(), const BotTrainer().learn(positions).toJson());
    });

    test('keeps what it knew if there is nothing to learn from', () {
      const known = PlanningWeights(cards: {'A-001': (hand: 1, play: 2)});
      final same = const BotTrainer().learn(const [], start: known);
      expect(same.toJson(), known.toJson());
    });
  });
}

/// Who wins from [last], the last state with something to decide.
PlayerSeat _winnerOf(GameEngine engine, CardCatalog catalog, GameState last) {
  final seat =
      last.pendingPrompt?.player ??
      last.battle?.defenderSeat ??
      last.activePlayer;
  return engine
      .applyAction(last, seat, SoloBot(catalog).chooseAction(last, seat))
      .valueOrNull!
      .winner!;
}

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog, writesLog: false);
  const effort = PlanningEffort(guesses: 1, moves: 6);
  PlayerSeat seatOf(GameState state) =>
      state.pendingPrompt?.player ??
      state.battle?.defenderSeat ??
      state.activePlayer;

  /// Every decision of [matches] matches in which both bots have [style].
  List<(GameState, PlayerSeat, PlannedMove)> decisionsOf(
    BotStyle style, {
    int matches = 1,
  }) {
    final bot = SoloBot(
      catalog,
      difficulty: .planning,
      effort: effort,
      style: style,
    );
    const colors = CardColor.values;
    final found = <(GameState, PlayerSeat, PlannedMove)>[];
    for (var i = 0; i < matches; i++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: buildStarterDeck(colors[i % colors.length]),
            p2Deck: buildStarterDeck(colors[(i + 1) % colors.length]),
            seed: simulationSeed(5, i),
          )
          .valueOrNull!;
      while (!state.isGameOver) {
        final seat = seatOf(state);
        final planned = bot.decide(state, seat);
        found.add((state, seat, planned));
        state = engine.applyAction(state, seat, planned.action).valueOrNull!;
      }
    }
    return found;
  }

  /// The share of the attacks that go for a Character.
  double fightsOf(BotStyle style) {
    final attacks = [
      for (final (state, seat, planned) in decisionsOf(style, matches: 10))
        if (planned.action case DeclareAttackAction(:final targetInstanceId))
          targetInstanceId != state.boardOf(seat.opponent).leader.instanceId,
    ];
    return attacks.where((isFight) => isFight).length / attacks.length;
  }

  test('a careful bot fights Characters more often than an aggressive one', () {
    final aggressive = fightsOf(.aggressive);
    final careful = fightsOf(.careful);
    expect(careful, greaterThan(aggressive * 1.5));
  });

  test('a style only decides between moves that are nearly as good', () {
    for (final style in BotStyle.values) {
      final styled = [
        for (final (_, _, planned) in decisionsOf(style, matches: 2))
          if (planned.why == .style) planned,
      ];
      expect(styled, style == .balanced ? isEmpty : isNotEmpty);
      for (final PlannedMove(:scores, :ownScore, :chances) in styled) {
        expect(chances.first, greaterThan(chances[1] - .11));
        expect(ownScore, lessThanOrEqualTo(scores.first));
        // With one guess, a chance to win counts twice as much in the scores
        // as on the scale of the styles, where this was 2.
        expect(scores.first - ownScore!, lessThanOrEqualTo(4));
      }
    }
  });

  test('a style changes nothing else about the decision', () {
    final styled = SoloBot(
      catalog,
      difficulty: .planning,
      effort: effort,
      style: .careful,
    );
    var same = 0;
    for (final (state, seat, planned) in decisionsOf(.balanced)) {
      final other = styled.decide(state, seat);
      if (other.why == .style) {
        // The same moves with the same chances, in another order.
        expect(
          {for (final move in other.moves) move.toJson().toString()},
          {for (final move in planned.moves) move.toJson().toString()},
        );
      } else {
        expect(other.action.toJson(), planned.action.toJson());
        same++;
      }
    }
    expect(same, greaterThan(20));
  });

  test('what the best move prepares comes first', () {
    const moves = [
      (worth: 10.0, chance: .5, liked: null),
      (worth: 9.9, chance: .5, liked: 1.0),
    ];
    for (final style in BotStyle.values) {
      expect(style.choose(moves, hasHunches: true), 0);
    }
  });

  test('takes what it likes, unless that is much worse', () {
    int choose(double worth, {double chance = .5, bool hasHunches = true}) =>
        BotStyle.aggressive.choose([
          (worth: 10, chance: .5, liked: -1),
          (worth: 9.9, chance: .5, liked: null),
          (worth: worth, chance: chance, liked: 1),
        ], hasHunches: hasHunches);
    expect(choose(5), 2);
    expect(choose(3), 0);
    expect(choose(9, chance: .45), 2);
    expect(choose(9, chance: .3), 0);
    // Without a network, the same difference means more.
    expect(choose(9, hasHunches: false), 2);
    expect(choose(5, hasHunches: false), 0);
  });

  test('is found by its name', () {
    for (final style in BotStyle.values) {
      expect(BotStyle.fromName(' ${style.name.toUpperCase()} '), style);
    }
    expect(() => BotStyle.fromName('reckless'), throwsArgumentError);
  });
}

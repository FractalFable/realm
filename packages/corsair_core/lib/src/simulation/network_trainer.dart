import 'dart:math' as math;
import 'dart:typed_data';

import '../bot_network.dart';
import '../card_catalog.dart';
import '../deck.dart';
import '../game_engine.dart';
import '../game_state.dart';
import '../planning_bot.dart';
import '../rng.dart';
import '../solo_bot.dart';
import 'match_simulation.dart';

/// A match that a bot played to learn from, small enough to keep millions.
///
/// It has only what the bot thought at each decision. [replay] plays the match
/// again to see the table, so a later network can look at other things. That
/// needs the same cards, decks, and version of the engine. Whoever keeps
/// matches has to note these, because [replay] notices most differences but
/// not all.
class const PracticeMatch({
  required final int seed,

  /// Who won, or `null` if nobody did.
  required final PlayerSeat? winner,

  /// For each decision: which move was made, how many were compared, and for
  /// each of these its number and how good it was, from 0 to 255. Numbers count
  /// in [PlanningBot.distinctMoves].
  required final Uint8List decisions,
}) {
  /// Plays a match between two bots. [first] has the first turn.
  ///
  /// [curiosity] is how often a bot makes a move that is good but not always the
  /// one it likes best, so that it sees where that leads.
  static PracticeMatch play(
    CardCatalog catalog, {
    required DeckList first,
    required DeckList second,
    required int seed,
    required PlanningBot firstBot,
    required PlanningBot secondBot,
    double curiosity = .15,
  }) {
    final decisions = BytesBuilder(copy: false);
    var random = SeededRng(simulationSeed(seed, 1));
    double draw() {
      final (value, next) = random.nextUint32();
      random = next;
      return value / 0x100000000;
    }

    final last = _walk(catalog, first, second, seed, (state, seat, distinct) {
      final planned = (seat == .p1 ? firstBot : secondBot).decide(state, seat);
      final shares = _sharesOf(planned.scores);
      var chosen = 0;
      if (draw() < curiosity) {
        var rest = draw();
        while (chosen < shares.length - 1 && rest >= shares[chosen]) {
          rest -= shares[chosen];
          chosen++;
        }
      }
      final numbers = [
        for (final move in planned.moves)
          distinct.indexWhere((other) => _isSame(move, other)),
      ];
      if (numbers.length > 255 || numbers.any((n) => n < 0 || n > 255)) {
        throw StateError('A move does not fit into the record.');
      }
      decisions.add([
        numbers[chosen],
        numbers.length,
        for (final (i, number) in numbers.indexed) ...[
          number,
          (shares[i] * 255).round(),
        ],
      ]);
      return numbers[chosen];
    });
    return PracticeMatch(
      seed: seed,
      winner: last.winner,
      decisions: decisions.takeBytes(),
    );
  }

  /// Shows [onTurn] the start of each turn after the first, and [onDecision]
  /// each choice with how good its moves were, which adds up to 1.
  ///
  /// Throws a [StateError] if the match can't go the same way as before, because
  /// the cards or the engine have changed or [decisions] are damaged.
  void replay(
    CardCatalog catalog, {
    required DeckList first,
    required DeckList second,
    required void Function(GameState state) onTurn,
    required void Function(
      GameState state,
      PlayerSeat seat,
      List<GameAction> moves,
      List<double> shares,
    )
    onDecision,
  }) {
    var at = 0;
    final last = _walk(catalog, first, second, seed, (state, seat, distinct) {
      int next(int limit) => at < decisions.length && decisions[at] < limit
          ? decisions[at++]
          : throw StateError('This match was played with other rules.');
      final chosen = next(distinct.length);
      final count = next(256);
      final shares = List<double>.filled(distinct.length, 0);
      var sum = 0;
      var isListed = false;
      for (var i = 0; i < count; i++) {
        final number = next(distinct.length);
        final share = next(256);
        isListed |= number == chosen;
        shares[number] += share;
        sum += share;
      }
      if (!isListed) {
        throw StateError('This match was played with other rules.');
      }
      for (var i = 0; i < shares.length; i++) {
        shares[i] /= math.max(1, sum);
      }
      onDecision(state, seat, distinct, shares);
      return chosen;
    }, onTurn: onTurn);
    if (at != decisions.length || last.winner != winner) {
      throw StateError('This match was played with other rules.');
    }
  }

  static bool _isSame(GameAction a, GameAction b) =>
      identical(a, b) || '${a.toJson()}' == '${b.toJson()}';

  static List<double> _sharesOf(List<double> scores) {
    final most = scores.reduce(math.max);
    final sizes = [for (final score in scores) math.exp(score - most)];
    final sum = sizes.reduce((a, b) => a + b);
    return [for (final size in sizes) size / sum];
  }

  /// Plays a match in which [choose] gives the number of each move.
  static GameState _walk(
    CardCatalog catalog,
    DeckList first,
    DeckList second,
    int seed,
    int Function(GameState state, PlayerSeat seat, List<GameAction> distinct)
    choose, {
    void Function(GameState state)? onTurn,
  }) {
    final engine = GameEngine(catalog, writesLog: false);
    final simple = SoloBot(catalog);
    var state = switch (engine.createMatch(
      matchId: 'practice',
      p1Deck: first,
      p2Deck: second,
      seed: seed,
    )) {
      EngineOk(:final value) => value,
      EngineErr(:final error) => throw ArgumentError(error.message),
    };
    var turn = 1;
    for (var i = 0; i < maxSimulatedActions && !state.isGameOver; i++) {
      final prompt = state.pendingPrompt;
      if (prompt == null && state.turnNumber > turn) {
        turn = state.turnNumber;
        onTurn?.call(state);
      }
      final seat =
          prompt?.player ?? state.battle?.defenderSeat ?? state.activePlayer;
      final GameAction action;
      if (prompt is ChooseTurnOrderPrompt) {
        action = ChooseTurnOrderAction(goFirst: seat == .p1);
      } else {
        // The bot chooses between these, too.
        final legal = simple.withoutWaste(
          engine.legalActions(state, seat),
          state,
          seat,
        );
        final distinct = legal.length == 1
            ? legal
            : PlanningBot.distinctMoves(
                state,
                seat,
                legal,
                simple.chooseFrom(legal, state, seat),
              );
        action = distinct.length == 1
            ? distinct.first
            : distinct[choose(state, seat, distinct)];
      }
      state = switch (engine.applyAction(state, seat, action)) {
        EngineOk(:final value) => value,
        EngineErr(:final error) => throw StateError(
          'This match was played with other rules: ${error.message}',
        ),
      };
    }
    return state;
  }
}

/// In which direction the numbers of a [BotNetwork] have to change, added up
/// over some [PracticeMatch]es. Several of these can work side by side.
class NetworkLesson {
  NetworkLesson(this.network, CardCatalog catalog)
    : slopes = Float32List(network.layout.length),
      _catalog = catalog,
      _input = NetworkInput(network, catalog),
      _run = NetworkRun(network);

  final BotNetwork network;

  /// One for each of [BotNetwork.values].
  final Float32List slopes;
  final CardCatalog _catalog;
  final NetworkInput _input;
  final NetworkRun _run;
  final Float64List _firstSlopes = Float64List(NetworkLayout.first);
  final Float64List _secondSlopes = Float64List(NetworkLayout.second);

  /// How wrong the network was about the winner, and how much its scores differ
  /// from what the bot found out by trying, added up over [turns] and
  /// [choices]. An even guess about the winner is wrong by 0.693.
  double winnerMiss = 0;
  double choiceMiss = 0;
  int turns = 0;
  int choices = 0;

  /// There are about seven choices for each turn, and the winner matters more.
  static const _winnerWeight = 4.0;

  /// Takes in what [match] teaches. One without a winner teaches nothing.
  void learn(
    PracticeMatch match, {
    required DeckList first,
    required DeckList second,
  }) {
    final winner = match.winner;
    if (winner == null) {
      return;
    }
    match.replay(
      _catalog,
      first: first,
      second: second,
      onTurn: (state) => learnWinner(state, winner),
      onDecision: learnChoice,
    );
  }

  void learnWinner(GameState state, PlayerSeat winner) {
    _input.readState(state, state.activePlayer, seesAll: true);
    _run.readState(_input);
    final lead = _run.leadOf(_input);
    final won = state.activePlayer == winner;
    // The same as -log(chance), without rounding it to 0.
    winnerMiss += math.log(1 + math.exp(won ? -lead : lead));
    turns++;
    final miss = (1 / (1 + math.exp(-lead)) - (won ? 1 : 0)) * _winnerWeight;
    final values = network.values;
    final at = network.layout.valueAt;
    for (var j = 0; j < NetworkLayout.second; j++) {
      slopes[at + j] += miss * _run.secondSums[j];
      _secondSlopes[j] = miss * values[at + j];
    }
    final dense = _input.dense;
    for (var i = 0; i < dense.length; i++) {
      slopes[at + NetworkLayout.second + i] += miss * dense[i];
    }
    _goBack();
  }

  /// [shares] says how good each of [moves] is, where the first is what the
  /// simple bot would do.
  void learnChoice(
    GameState state,
    PlayerSeat seat,
    List<GameAction> moves,
    List<double> shares,
  ) {
    const second = NetworkLayout.second;
    _input
      ..readState(state, seat, seesAll: false)
      ..readMoves(state, seat, moves, moves.first);
    _run.readState(_input);
    final scores = _run.scoresOf(_input);
    final most = scores.reduce(math.max);
    var sum = 0.0;
    for (final score in scores) {
      sum += math.exp(score - most);
    }
    _secondSlopes.fillRange(0, second, 0);
    final values = network.values;
    for (var m = 0; m < scores.length; m++) {
      final share = math.exp(scores[m] - most) / sum;
      if (shares[m] > 0) {
        choiceMiss += shares[m] * math.log(shares[m] / math.max(share, 1e-12));
      }
      final miss = share - shares[m];
      for (var f = _input.moveStarts[m]; f < _input.moveStarts[m + 1]; f++) {
        final row = network.layout.moveRow(_input.moveFeatures[f]);
        final part = miss * _input.moveAmounts[f];
        for (var j = 0; j < second; j++) {
          slopes[row + j] += part * _run.secondSums[j];
          _secondSlopes[j] += part * values[row + j];
        }
        slopes[row + second] += part;
      }
    }
    choices++;
    _goBack();
  }

  /// From the second layer to the rows of the cards.
  void _goBack() {
    const first = NetworkLayout.first;
    const second = NetworkLayout.second;
    final values = network.values;
    final layout = network.layout;
    final added = layout.hiddenAt + first * second;
    for (var j = 0; j < second; j++) {
      if (_run.secondSums[j] > 0) {
        slopes[added + j] += _secondSlopes[j];
      } else {
        _secondSlopes[j] = 0;
      }
    }
    var row = layout.hiddenAt;
    for (var i = 0; i < first; i++) {
      final sum = _run.firstSums[i];
      var slope = 0.0;
      if (sum > 0) {
        for (var j = 0; j < second; j++) {
          final part = _secondSlopes[j];
          slope += part * values[row + j];
          slopes[row + j] += part * sum;
        }
      }
      _firstSlopes[i] = slope;
      row += second;
    }
    for (var r = 0; r < _input.rowCount; r++) {
      final row = _input.rows[r];
      for (var i = 0; i < first; i++) {
        slopes[row + i] += _firstSlopes[i];
      }
    }
    row = layout.denseAt;
    for (final amount in _input.dense) {
      if (amount != 0) {
        for (var i = 0; i < first; i++) {
          slopes[row + i] += amount * _firstSlopes[i];
        }
      }
      row += first;
    }
  }

  /// Forgets everything, for the next few matches.
  void clear() {
    slopes.fillRange(0, slopes.length, 0);
    winnerMiss = 0;
    choiceMiss = 0;
    turns = 0;
    choices = 0;
  }
}

/// Changes a [BotNetwork] as [NetworkLesson]s say, in many small steps.
class NetworkTrainer {
  /// [mean], [spread], and [steps] are those of an earlier trainer that this
  /// one goes on for.
  NetworkTrainer(
    this.network, {
    this.forgetting = .01,
    Float32List? mean,
    Float32List? spread,
    this.steps = 0,
  }) : mean = mean ?? Float32List(network.layout.length),
       spread = spread ?? Float32List(network.layout.length);

  final BotNetwork network;

  /// How fast numbers shrink that no match speaks for.
  final double forgetting;

  /// The slope of each number over the last steps, and the square of it.
  final Float32List mean;
  final Float32List spread;

  /// Steps so far.
  int steps;

  /// Goes one step of about [pace] with each number, down the sum of [slopes]
  /// over [count] matches.
  void step(Iterable<Float32List> slopes, int count, {double pace = .001}) {
    if (count <= 0) {
      throw ArgumentError.value(count, 'count', 'must be positive.');
    }
    // Adam: steps of about the same size for each number.
    steps++;
    final fresh = 1 / (1 - math.pow(.9, steps));
    final wide = 1 / (1 - math.pow(.999, steps));
    final values = network.values;
    final parts = [...slopes];
    for (var i = 0; i < values.length; i++) {
      var slope = 0.0;
      for (final part in parts) {
        slope += part[i];
      }
      slope /= count;
      final slow = mean[i] = .9 * mean[i] + .1 * slope;
      final square = spread[i] = .999 * spread[i] + .001 * slope * slope;
      values[i] -=
          pace *
          (slow * fresh / (math.sqrt(square * wide) + 1e-6) +
              forgetting * values[i]);
    }
  }
}

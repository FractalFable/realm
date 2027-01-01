import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../game_engine.dart';
import '../game_state.dart';
import '../match_terms.dart';
import '../planning_bot.dart';
import '../solo_bot.dart';

/// Result of one match that [simulateMatch] played.
@immutable
class const SimulatedMatch({
  /// Seat that won, where `p1` went first, or `null` if the match was stopped.
  required final PlayerSeat? winner,

  /// Turn on which the match ended.
  required final int turns,
});

/// Actions after which [simulateMatch] stops a match that never ends. Real
/// matches need about 100.
const int maxSimulatedActions = 2000;

/// Plays one match between two decks, with a [SoloBot] in both seats.
///
/// [first] takes the first turn. Both play at [difficulty], unless [second] has
/// a [secondDifficulty]. The same arguments always give the same match.
/// Throws [ArgumentError] if a deck is not legal in [catalog].
// realm-allow-unused: tools that play many matches use it.
SimulatedMatch simulateMatch(
  CardCatalog catalog, {
  required DeckList first,
  required DeckList second,
  required int seed,
  BotDifficulty difficulty = .tactical,
  BotDifficulty? secondDifficulty,
  PlanningEffort effort = const PlanningEffort(),
  PlanningWeights? firstWeights,
  PlanningWeights? secondWeights,
  MatchTerms terms = .standard,
  void Function(GameState state)? onState,
}) {
  SimulatedMatch? result;
  for (final step in simulateMatchSteps(
    catalog,
    first: first,
    second: second,
    seed: seed,
    difficulty: difficulty,
    secondDifficulty: secondDifficulty,
    effort: effort,
    firstWeights: firstWeights,
    secondWeights: secondWeights,
    terms: terms,
    onState: onState,
  )) {
    result = step;
  }
  return result!;
}

/// Like [simulateMatch], but gives `null` after every move and the result at
/// the end, for callers that have something else to do in between. [onState]
/// gets the match after every move, with its log.
///
/// With [choosesOrder], [first] only sits at `p1`, and whoever [seed] names
/// says whether they go first, as at the table.
Iterable<SimulatedMatch?> simulateMatchSteps(
  CardCatalog catalog, {
  required DeckList first,
  required DeckList second,
  required int seed,
  BotDifficulty difficulty = .tactical,
  BotDifficulty? secondDifficulty,
  PlanningEffort effort = const PlanningEffort(),
  PlanningWeights? firstWeights,
  PlanningWeights? secondWeights,
  MatchTerms terms = .standard,
  bool choosesOrder = false,
  void Function(GameState state)? onState,
}) sync* {
  final engine = GameEngine(catalog, writesLog: onState != null);
  final bot = SoloBot(
    catalog,
    difficulty: difficulty,
    effort: effort,
    weights: firstWeights,
  );
  final secondBot = SoloBot(
    catalog,
    difficulty: secondDifficulty ?? difficulty,
    effort: effort,
    weights: secondWeights,
  );
  final created = engine.createMatch(
    matchId: 'simulation',
    p1Deck: first,
    p2Deck: second,
    seed: seed,
    terms: terms,
  );
  var state = switch (created) {
    EngineOk(:final value) => value,
    EngineErr(:final error) => throw ArgumentError(error.message),
  };
  for (var i = 0; i < maxSimulatedActions && !state.isGameOver; i++) {
    final prompt = state.pendingPrompt;
    final seat =
        prompt?.player ?? state.battle?.defenderSeat ?? state.activePlayer;
    // Turn order is fixed, so that each deck gets the same number of first
    // turns and the statistics don't depend on what the bot would choose.
    final action = prompt is ChooseTurnOrderPrompt && !choosesOrder
        ? ChooseTurnOrderAction(goFirst: seat == .p1)
        : (seat == .p1 ? bot : secondBot).chooseAction(state, seat);
    state = switch (engine.applyAction(state, seat, action)) {
      EngineOk(:final value) => value,
      EngineErr(:final error) => throw StateError('Bot move refused: $error'),
    };
    onState?.call(state);
    yield null;
  }
  yield SimulatedMatch(winner: state.winner, turns: state.turnNumber);
}

/// Seed of match [index] in a run that starts from [base].
///
/// The engine's generator turns neighboring seeds into similar shuffles, so
/// plain `base + index` would play nearly the same match again and again.
int simulationSeed(int base, int index) {
  var x = _multiply32(base ^ _multiply32(index + 1, 0x9E3779B1), 0x85EBCA6B);
  x ^= x >>> 13;
  x = _multiply32(x, 0xC2B2AE35);
  return (x ^ (x >>> 16)) & 0xFFFFFFFF;
}

/// 32-bit product that is also exact in JavaScript, where integers are doubles.
int _multiply32(int a, int b) {
  final low = (a & 0xFFFF) * b;
  final high = ((((a >>> 16) & 0xFFFF) * b) & 0xFFFF) * 0x10000;
  return (low + high) & 0xFFFFFFFF;
}

import 'package:corsair_core/corsair_core.dart';

/// Every move of a few bot matches, and a deck that improved. `web_parity_test.dart` runs this on the
/// Dart VM and as JavaScript.
void main() {
  // The output is what the test compares.
  // ignore: avoid_print
  playBotMatches().forEach(print);
}

List<String> playBotMatches() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final moves = <String>[];
  for (final (seed, difficulty) in [
    for (final difficulty in BotDifficulty.values)
      for (final seed in [7, 0x9E3779B1, 0xFFFFFFFF]) (seed, difficulty),
  ]) {
    final bot = SoloBot(catalog, difficulty: difficulty);
    var state = engine
        .createMatch(
          matchId: 'parity',
          p1Deck: buildStarterDeck(.blue),
          p2Deck: buildEx02StarterDeck(),
          seed: seed,
        )
        .valueOrNull!;
    while (!state.isGameOver) {
      final seat =
          state.pendingPrompt?.player ??
          state.battle?.defenderSeat ??
          state.activePlayer;
      final action = bot.chooseAction(state, seat);
      state = engine.applyAction(state, seat, action).valueOrNull!;
      moves.add('${difficulty.name} $seed ${seat.name} ${action.toJson()}');
    }
  }
  final decks = [
    for (final color in <CardColor>[.red, .yellow])
      MetaDeck(deck: buildStarterDeck(color)),
  ];
  final done = DeckImprover(
    catalog: catalog,
    meta: decks,
    effort: const ImproverEffort(
      rounds: 3,
      swapsPerRound: 4,
      pairsPerSwap: 14,
      finalPairs: 10,
    ),
  ).run(decks.first.deck).last;
  return moves..add('${done.gamesPlayed} ${done.deck.toJson()}');
}

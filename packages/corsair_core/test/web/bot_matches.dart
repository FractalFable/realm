import 'package:corsair_core/corsair_core.dart';

/// Every move of a few bot matches, and a deck that improved. `web_parity_test.dart` runs this on the
/// Dart VM and as JavaScript.
Future<void> main() async {
  // The output is what the test compares.
  // ignore: avoid_print
  (await playBotMatches()).forEach(print);
}

Future<List<String>> playBotMatches() async {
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
  moves.addAll(_networkMoves(catalog, engine));
  final decks = [
    for (final color in <CardColor>[.red, .yellow])
      MetaDeck(deck: buildStarterDeck(color)),
  ];
  final done = await DeckImprover(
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

/// Moves of a bot with a network, and exactly how good it finds them.
List<String> _networkMoves(CardCatalog catalog, GameEngine engine) {
  final deck = buildStarterDeck(.red);
  final network = BotNetwork.untrained([
    deck.leaderId,
    for (final entry in deck.mainDeck) entry.cardId,
  ]);
  // An untrained one has zeros there, which would hide a difference.
  for (var i = network.layout.valueAt; i < network.values.length; i++) {
    network.values[i] += (i * 37 % 101 - 50) / 500;
  }
  final bot = PlanningBot(catalog, weights: PlanningWeights(network: network));
  var state = engine
      .createMatch(matchId: 'parity', p1Deck: deck, p2Deck: deck, seed: 11)
      .valueOrNull!;
  final moves = <String>[];
  while (!state.isGameOver) {
    final seat =
        state.pendingPrompt?.player ??
        state.battle?.defenderSeat ??
        state.activePlayer;
    final planned = bot.decide(state, seat);
    state = engine.applyAction(state, seat, planned.action).valueOrNull!;
    moves.add(
      'network ${planned.action.toJson()} '
      '${planned.scores.first.toStringAsFixed(6)}',
    );
  }
  return moves;
}

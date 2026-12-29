import 'package:corsair_core/corsair_core.dart';

/// A run whose player has chosen a Leader.
ArenaRun begun(ArenaEngine engine, {int seed = 7}) {
  final run = ArenaRun(seed: seed);
  return engine.chooseLeader(run, engine.leaderOffers(run).first.id);
}

/// [begun] with a whole deck.
ArenaRun drafted(ArenaEngine engine, {int seed = 7}) {
  var run = begun(engine, seed: seed);
  while (engine.stageOf(run) == .draft) {
    run = engine.pick(run, engine.offerIn(run)!.cards.first.id);
  }
  return run;
}

/// [run] after its next match.
ArenaRun after(ArenaEngine engine, ArenaRun run, {required bool hasWon}) =>
    engine.finishMatch(run, matchId: engine.matchIdOf(run)!, hasWon: hasWon);

/// One run for each page, by its name.
Map<String, ArenaRun?> runsForEachPage(ArenaEngine engine) {
  final ready = drafted(engine);
  final later = ready.copyWith(wins: 5, losses: 2);
  return {
    'the choice of a Leader': null,
    'the first card': begun(engine),
    'a match': ready,
    'a late match': later,
    'trades after a win': after(engine, ready, hasWon: true),
    'trades after a loss': after(engine, ready, hasWon: false),
    'a lost run': after(engine, later, hasWon: false),
    'a won run': after(engine, later.copyWith(wins: 6), hasWon: true),
    'an unfinished draft': engine.retire(begun(engine)),
  };
}

import 'package:corsair_core/corsair_core.dart';

/// The turn at each step of [record], from step 0 on, played with [catalog].
List<int> turnsOf(CardCatalog catalog, ReplayRecord record) {
  final engine = GameEngine(catalog, writesLog: false);
  var state = engine
      .createMatch(
        matchId: record.matchId,
        p1Deck: record.p1Deck,
        p2Deck: record.p2Deck,
        seed: record.seed,
        terms: record.terms,
      )
      .valueOrNull;
  final turns = [state?.turnNumber ?? 0];
  for (final ReplayActionEntry(:actor, :action) in record.actions) {
    if (state != null) {
      state = engine.replayAction(state, actor, action).valueOrNull;
    }
    turns.add(state?.turnNumber ?? turns.last);
  }
  return turns;
}

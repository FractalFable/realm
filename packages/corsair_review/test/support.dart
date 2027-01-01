import 'package:corsair_core/corsair_core.dart';

final catalog = buildDefaultCorsairCatalog();

/// The start of a match between two bots.
ReplayRecord playedMatch({int actions = 40}) {
  final engine = GameEngine(catalog);
  final (p1, p2) = (buildStarterDeck(.red), buildStarterDeck(.blue));
  var state = engine
      .createMatch(matchId: 'm', p1Deck: p1, p2Deck: p2, seed: 5)
      .valueOrNull!;
  final bot = SoloBot(catalog);
  final played = <ReplayActionEntry>[];
  while (!state.isGameOver && played.length < actions) {
    final seat = engine.legalActions(state, .p1).isNotEmpty
        ? PlayerSeat.p1
        : PlayerSeat.p2;
    final action = bot.chooseAction(state, seat);
    state = engine.applyAction(state, seat, action).valueOrNull!;
    played.add(
      ReplayActionEntry(seq: state.sequence, actor: seat, action: action),
    );
  }
  return ReplayRecord(
    matchId: 'm',
    packVersion: '1',
    seed: 5,
    p1Deck: p1,
    p2Deck: p2,
    actions: played,
  );
}

/// A decision at [step], in which [loss] was given away.
ReviewedMove decision(int step, {double loss = 0, double? winMissed}) =>
    ReviewedMove(
      kind: .play,
      step: step,
      turn: step ~/ 5 + 1,
      played: 'end the phase',
      chance: 0.4,
      better: loss == 0 ? null : 'play Deckhand (EX01-003)',
      betterChance: loss == 0 ? null : 0.4 + loss,
      winMissed: winMissed,
    );

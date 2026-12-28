import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  test('a match always waits for the player who can move', () {
    final catalog = buildStarterCatalog();
    final engine = GameEngine(catalog);
    final bot = SoloBot(catalog);
    var turnsOfTheOther = 0;
    for (var seed = 1; seed <= 6; seed++) {
      var state = engine
          .createMatch(
            matchId: 'waits-$seed',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.blue),
            seed: seed,
          )
          .valueOrNull!;
      while (!state.isGameOver) {
        final seat = state.waitsFor!;
        expect(engine.legalActions(state, seat), isNotEmpty);
        expect(engine.legalActions(state, seat.opponent), isEmpty);
        if (seat != state.activePlayer) turnsOfTheOther++;
        state = engine
            .applyAction(state, seat, bot.chooseAction(state, seat))
            .valueOrNull!;
      }
      expect(state.waitsFor, isNull);
    }
    expect(turnsOfTheOther, greaterThan(20));
  });
}

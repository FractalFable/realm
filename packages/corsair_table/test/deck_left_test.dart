import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/src/deck_left.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final decks = {
    PlayerSeat.p1: buildEx02StarterDeck(),
    PlayerSeat.p2: buildStarterDeck(.blue),
  };

  test('counts what is in the deck and face down, in whole matches', () {
    final bot = SoloBot(catalog, difficulty: .tactical);
    var checked = 0;
    for (var seed = 1; seed <= 6; seed++) {
      var state = engine
          .createMatch(
            matchId: 'm$seed',
            p1Deck: decks[PlayerSeat.p1]!,
            p2Deck: decks[PlayerSeat.p2]!,
            seed: seed,
          )
          .valueOrNull!;
      for (var step = 0; step < 600 && !state.isGameOver; step++) {
        for (final MapEntry(key: seat, value: deck) in decks.entries) {
          final board = state.boardOf(seat);
          final hidden = <String, int>{
            for (final entry in deck.mainDeck) entry.cardId: 0,
          };
          for (final card in [
            ...board.deck,
            ...board.life.where((card) => !card.faceUp),
          ]) {
            hidden[card.cardId] = hidden[card.cardId]! + 1;
          }
          final seen = projectGameState(state, seat == .p1 ? .p1 : .p2);
          expect(
            cardsLeft(deck, seen, seat),
            hidden,
            reason:
                'seed $seed, step $step, ${seat.name}, '
                '${state.pendingPrompt.runtimeType}',
          );
          checked++;
        }
        final seat = state.waitsFor!;
        state = engine
            .applyAction(state, seat, bot.decide(state, seat).action)
            .valueOrNull!;
      }
    }
    expect(checked, greaterThan(500));
  });
}

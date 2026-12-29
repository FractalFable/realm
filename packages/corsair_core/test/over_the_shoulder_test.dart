import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  test('whoever looks over the shoulder of a player sees what they see, but no '
      'choice that is only theirs', () {
    final catalog = buildDefaultCorsairCatalog();
    final engine = GameEngine(catalog);
    final bot = SoloBot(catalog);
    final hidden = <String>{};
    var secrets = 0;
    for (var seed = 1; seed <= 6; seed++) {
      var state = engine
          .createMatch(
            matchId: 'solo_$seed',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.blue),
            seed: seed,
          )
          .valueOrNull!;
      while (!state.isGameOver) {
        for (final (viewer, seat) in [
          (ViewerRole.p1, PlayerSeat.p1),
          (ViewerRole.p2, PlayerSeat.p2),
        ]) {
          final own = projectGameState(state, viewer);
          final other = projectGameState(state, .spectator);
          final seen = own.overTheShoulder(matchId: 'shared');
          expect(seen.viewer, ViewerRole.spectator);
          expect(seen.boardOf(seat).toJson(), own.boardOf(seat).toJson());
          expect(seen.boardOf(seat.opponent).visibleHand, isNull);
          expect(
            seen.pendingPrompt?.toJson(),
            other.pendingPrompt?.toJson(),
            reason: 'As for anybody else who watches.',
          );
          expect(
            {...seen.toJson(), 'p1': null, 'p2': null, 'log': null},
            {
              ...other.toJson(),
              'p1': null,
              'p2': null,
              'log': null,
              'matchId': 'shared',
            },
          );
          expect(seen.toJson()['log'], own.toJson()['log']);
          final told = {for (final entry in seen.log) entry.message};
          for (final entry in state.log) {
            if (entry.hiddenFor != seat.opponent) continue;
            secrets++;
            expect(told, isNot(contains(entry.fullMessage)));
          }
          if (own.pendingPrompt is VisiblePrompt &&
              seen.pendingPrompt is WaitingOnOpponentPrompt) {
            hidden.add('${own.pendingPrompt!.toJson()['kind']}');
          }
        }
        final seat = state.waitsFor!;
        state = engine
            .applyAction(state, seat, bot.decide(state, seat).action)
            .valueOrNull!;
      }
    }
    expect(secrets, isPositive);
    expect(hidden, isNotEmpty, reason: 'Otherwise this proves little.');
  });
}

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('each page is a place that others can hear of', () {
    const places = {
      CorsairRoutes.lobby: PlayerPlace.lobby,
      CorsairRoutes.results: PlayerPlace.lobby,
      CorsairRoutes.deckHelper: PlayerPlace.decks,
      CorsairRoutes.cardLists: PlayerPlace.cards,
      CorsairRoutes.playSolo: PlayerPlace.solo,
      CorsairRoutes.playWatch: PlayerPlace.solo,
      CorsairRoutes.learn: PlayerPlace.other,
      CorsairRoutes.learnMatch: PlayerPlace.solo,
      CorsairRoutes.arenaOnline: PlayerPlace.arena,
      CorsairRoutes.arenaMatch: PlayerPlace.arena,
      CorsairRoutes.voyage: PlayerPlace.voyage,
      CorsairRoutes.voyageFight: PlayerPlace.voyage,
      '/match/42': PlayerPlace.table,
      '/matches': PlayerPlace.other,
      CorsairRoutes.replay: PlayerPlace.other,
      CorsairRoutes.profile: PlayerPlace.other,
      '': PlayerPlace.other,
    };
    for (final MapEntry(key: path, value: place) in places.entries) {
      expect(CorsairRoutes.placeOf(path), place, reason: path);
    }
  });

  testWidgets('the server hears where the player is, once for each place', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dependencies = CorsairDependencies.offline();
    final said =
        (dependencies.lobbyRepository as FakeLobbyRepository).saidPlaces;
    await tester.pumpWidget(CorsairApp(dependencies: dependencies));
    await tester.pumpAndSettle();
    expect(said, [PlayerPlace.lobby]);

    final page = tester.element(find.byType(CorsairLobbyScreen));
    final router = GoRouter.of(page);
    for (final path in [
      CorsairRoutes.results,
      CorsairRoutes.voyage,
      CorsairRoutes.decks,
      CorsairRoutes.lobby,
    ]) {
      router.go(path);
      await tester.pumpAndSettle();
    }
    expect(said, <PlayerPlace>[.lobby, .voyage, .decks, .lobby]);
  });
}

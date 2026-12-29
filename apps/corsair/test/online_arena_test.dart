import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

void main() {
  final engine = ArenaEngine(buildDefaultCorsairCatalog());
  late FakeOnlineArenaRepository arena;
  late FakeMatchSessionRepository matches;

  Finder byName(String name) => find.byKey(ValueKey(name));

  /// Something turns while the player waits, so this does not settle.
  Future<void> pass(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await pass(tester);
    await tester.tap(byName(name));
    await pass(tester);
  }

  OnlineArenaDto says({int? waitedMs, String? matchId}) {
    var run = ArenaRun(seed: 5);
    run = engine.chooseLeader(run, engine.leaderOffers(run).first.id);
    while (engine.stageOf(run) == .draft) {
      run = engine.pick(run, engine.offerIn(run)!.cards.first.id);
    }
    return OnlineArenaDto(
      run: OnlineArenaRunDto(id: 'run', run: run),
      waitedMs: waitedMs,
      matchId: matchId,
    );
  }

  Future<void> open(
    WidgetTester tester, {
    required String at,
    OnlineArenaDto? answer,
    LobbyRepository? lobby,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    arena = FakeOnlineArenaRepository(
      isSignedIn: answer != null,
      answer: (_, _) async => Ok(answer!),
    );
    matches = FakeMatchSessionRepository();
    addTearDown(matches.dispose);
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(
          onlineArenaRepository: arena,
          matchRepository: matches,
          lobbyRepository: lobby,
          authRepository: FakePlayerAuthRepository(
            session: answer == null
                ? null
                : const SessionDto(
                    accountId: 'acc-1',
                    email: 'captain@example.com',
                    role: .member,
                    idleMinutes: 60,
                  ),
          ),
        ),
        initialLocation: at,
      ),
    );
    await pass(tester);
  }

  testWidgets('from the bots to the people, and to an account', (tester) async {
    await open(tester, at: CorsairRoutes.arena);
    await tap(tester, 'corsair_arena_people');
    expect(byName('corsair_arena_signed_out'), findsOneWidget);
    await tap(tester, 'corsair_arena_bots');
    expect(byName('corsair_arena_leader_0'), findsOneWidget);
    await tap(tester, 'corsair_arena_people');
    await tap(tester, 'corsair_arena_sign_in');
    expect(find.byType(OnlineArenaScreen), findsNothing);
    expect(arena.calls, isEmpty);
  });

  testWidgets('a match opens from any page, and leads back to the arena', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.arenaOnline, answer: says());
    arena.answer = (_, _) async => Ok(says(waitedMs: 0));
    await tap(tester, 'corsair_arena_find');
    expect(byName('corsair_arena_stop'), findsOneWidget);
    await tap(tester, 'corsair_nav_decks');
    expect(find.byType(OnlineArenaScreen), findsNothing);
    arena.answer = (_, _) async => Ok(says(matchId: 'm1'));
    await tester.pump(OnlineArenaDto.askInterval);
    await pass(tester);
    expect(matches.connectedMatchIds, ['m1']);
    final table = tester.widget<GameTableScreen>(find.byType(GameTableScreen));
    expect(table.exitLabel, 'Return to Arena');
    table.onBack!();
    await pass(tester);
    expect(byName('corsair_arena_rejoin'), findsOneWidget);
    // Who left stays away until they say so.
    await tester.pump(OnlineArenaDto.askInterval * 2);
    expect(find.byType(GameTableScreen), findsNothing);
    await tap(tester, 'corsair_arena_rejoin');
    expect(find.byType(GameTableScreen), findsOneWidget);
    // The old connection closes outside of the clock of the test.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await pass(tester);
    expect(matches.connectedMatchIds, ['m1', 'm1']);
  });

  testWidgets('a run goes on when its match is closed for good', (
    tester,
  ) async {
    final lobby = FakeLobbyRepository(
      activeMatch: ActiveMatchSummaryDto(
        matchId: 'm1',
        seat: .p1,
        mode: 'arena',
        opponentHandle: 'Ben',
        startedAt: DateTime.utc(2026),
      ),
    );
    addTearDown(lobby.dispose);
    await open(
      tester,
      at: CorsairRoutes.arenaOnline,
      answer: says(matchId: 'm1'),
      lobby: lobby,
    );
    expect(byName('corsair_arena_rejoin'), findsOneWidget);
    arena.answer = (_, _) async => Ok(says());
    await tap(tester, 'corsair_lobby_close_match_button');
    await tap(tester, 'corsair_close_match_confirm');
    expect(byName('corsair_arena_rejoin'), findsNothing);
    expect(byName('corsair_arena_find'), findsOneWidget);
  });

  testWidgets('a reload of the match still leads back to the arena', (
    tester,
  ) async {
    await open(
      tester,
      at: CorsairRoutes.match('m1'),
      answer: says(matchId: 'm1'),
    );
    expect(
      tester.widget<GameTableScreen>(find.byType(GameTableScreen)).exitLabel,
      'Return to Arena',
    );
    expect(matches.connectedMatchIds, ['m1']);
  });

  testWidgets('any other match leads to the lobby', (tester) async {
    await open(tester, at: CorsairRoutes.match('m2'), answer: says());
    expect(
      tester.widget<GameTableScreen>(find.byType(GameTableScreen)).exitLabel,
      'Return to Lobby',
    );
  });
}

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// The table without a match is only for who opens a replay from a file. On the
/// way into a match and out of it, not a single frame may show it.
void main() {
  late MemoryAppStorage storage;
  late FakeMatchSessionRepository online;

  setUp(() {
    storage = MemoryAppStorage();
    online = FakeMatchSessionRepository();
    addTearDown(online.dispose);
  });

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> expectNoEmptyTable(WidgetTester tester, String after) async {
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(Duration(milliseconds: frame == 0 ? 0 : 20));
      expect(
        find.text('No Active Match'),
        findsNothing,
        reason: 'frame $frame after $after',
      );
    }
  }

  Future<void> open(WidgetTester tester, {String? at}) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(
          storage: storage,
          localMatches: LocalMatchStore(storage),
          matchRepository: online,
          lobbyRepository: FakeLobbyRepository.preview(),
          authRepository: FakePlayerAuthRepository(
            session: const SessionDto(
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
    await expectNoEmptyTable(tester, 'the start at $at');
  }

  /// Taps [names] one after the other, and looks at each frame after each.
  Future<void> tapAll(WidgetTester tester, List<String> names) async {
    for (final name in names) {
      await tester.ensureVisible(byName(name));
      await expectNoEmptyTable(tester, 'scrolling to $name');
      await tester.tap(byName(name));
      await expectNoEmptyTable(tester, name);
    }
  }

  TableActive table(WidgetTester tester) =>
      tester.element(find.byType(GameTableScreen)).read<TableCubit>().state
          as TableActive;

  for (final (mode, start, goOn) in [
    (
      TableMode.soloBot,
      ['corsair_quick_solo_button'],
      'corsair_continue_solo_button',
    ),
    (
      TableMode.goldfish,
      ['corsair_quick_goldfish_button'],
      'corsair_continue_goldfish_button',
    ),
    (
      TableMode.bothSides,
      ['corsair_mode_both_sides_button', 'corsair_both_setup_start_button'],
      'corsair_mode_continue_both_sides_button',
    ),
  ]) {
    testWidgets('$mode: a new match, and going on with it', (tester) async {
      await open(tester);
      await tapAll(tester, start);
      expect(table(tester).mode, mode);
      final TableActive(:projectedState) = table(tester);
      await tapAll(tester, ['corsair_back', goOn]);
      expect(table(tester).projectedState.matchId, projectedState.matchId);
      // Also right after a reload.
      final path = switch (mode) {
        .goldfish => CorsairRoutes.playGoldfish,
        .bothSides => CorsairRoutes.playBothSides,
        _ => CorsairRoutes.playSolo,
      };
      await open(tester, at: path);
      expect(table(tester).projectedState.matchId, projectedState.matchId);
      await tapAll(tester, ['corsair_back']);
      expect(find.byType(GameTableScreen), findsNothing);
    });
  }

  testWidgets('a match between two bots', (tester) async {
    await open(tester);
    await tapAll(tester, [
      'corsair_mode_watch_button',
      'corsair_watch_setup_start_button',
    ]);
    expect(table(tester).replayPlaying, isTrue);
    await tapAll(tester, ['corsair_back']);
  });

  testWidgets('a replay', (tester) async {
    await open(tester);
    await tapAll(tester, ['corsair_lobby_watch_replay_match-preview-1']);
    expect(table(tester).mode, TableMode.replay);
    await tapAll(tester, ['corsair_back']);
  });

  testWidgets('an online match', (tester) async {
    await open(tester);
    final router = GoRouter.of(
      tester.element(byName('corsair_shell_scaffold')),
    );
    for (final id in ['match-1', 'match-2']) {
      router.go(CorsairRoutes.match(id));
      await expectNoEmptyTable(tester, 'the way to $id');
      expect(find.text('Joining match $id...'), findsOneWidget);
      await tapAll(tester, ['corsair_back']);
    }
    // The connection of the last one is still open when the next match begins.
    router.go(CorsairRoutes.match('match-3'));
    await expectNoEmptyTable(tester, 'the way to match-3');
    router.go(CorsairRoutes.playSolo);
    await expectNoEmptyTable(tester, 'the way from match-3 to a solo match');
    // A stream says that it is cancelled outside the fake clock.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await expectNoEmptyTable(tester, 'the end of match-3');
    expect(table(tester).mode, TableMode.soloBot);
  });
}

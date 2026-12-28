import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  final catalog = buildDefaultCorsairCatalog();
  late FakeMatchSessionRepository server;
  late FakeMatchReplayRepository replays;
  late TableCubit cubit;
  late ReplayRecord record;

  GameState at(int step) => replayToStep(catalog, record, step).valueOrNull!;

  /// A match between people that Player 1 has given up after 30 moves.
  setUpAll(() {
    final engine = GameEngine(catalog);
    final bot = SoloBot(catalog);
    final (p1Deck, p2Deck) = (buildStarterDeck(.red), buildStarterDeck(.blue));
    var state = engine
        .createMatch(
          matchId: 'online-1',
          p1Deck: p1Deck,
          p2Deck: p2Deck,
          seed: 5,
        )
        .valueOrNull!;
    final actions = <ReplayActionEntry>[];
    void act(PlayerSeat seat, GameAction action) {
      state = engine.applyAction(state, seat, action).valueOrNull!;
      actions.add(
        ReplayActionEntry(seq: state.sequence, actor: seat, action: action),
      );
    }

    while (actions.length < 30) {
      final seat = PlayerSeat.values.firstWhere(
        (seat) => engine
            .legalActions(state, seat)
            .any((action) => action is! ConcedeAction),
      );
      act(seat, bot.chooseAction(state, seat));
    }
    act(.p1, const ConcedeAction());
    record = ReplayRecord(
      matchId: 'online-1',
      packVersion: '1',
      seed: 5,
      p1Deck: p1Deck,
      p2Deck: p2Deck,
      actions: actions,
    );
  });

  setUp(() {
    server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    replays = FakeMatchReplayRepository();
    cubit = TableCubit(
      catalog: catalog,
      onlineRepository: server,
      matchReplays: replays,
      reconnectDelay: (_) async {},
    );
    addTearDown(cubit.close);
  });

  TableActive table() => cubit.state as TableActive;

  Future<void> show(int step, {ViewerRole viewer = .p2}) async {
    server.emit(
      MatchSnapshotMessage(
        state: projectGameState(at(step), viewer),
        p1Handle: 'Ana',
        p2Handle: 'Ben',
      ),
    );
    await Future<void>.value();
  }

  MatchReplayResponse replay(List<int> checkpoints) => MatchReplayResponse(
    summary: ReplaySummaryDto(
      matchId: 'online-1',
      p1Handle: 'Ana',
      p2Handle: 'Ben',
      winnerSeat: .p2,
      endReason: .concede,
      actionCount: record.actions.length,
      startedAt: DateTime.utc(2026),
      endedAt: DateTime.utc(2026),
    ),
    record: record.withCheckpoints(checkpoints),
  );

  Future<void> pumpTable(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('in a match against a person', () {
    setUp(() => cubit.joinOnlineMatch(matchId: 'online-1'));

    test('a player can mark what they see, until the end', () async {
      await show(12);
      expect(cubit.canMarkMoment, isTrue);
      expect(await cubit.markOnlineMoment(), isNull);
      expect(replays.checkpoints, [('online-1', at(12).sequence)]);
      // Going back would be unfair.
      expect(cubit.canGoBackToCheckpoint, isFalse);
      expect(cubit.canOpenOnlineReplay, isFalse);

      await show(31);
      expect(cubit.canMarkMoment, isFalse);
      expect(await cubit.markOnlineMoment(), isNotNull);
      expect(replays.checkpoints, hasLength(1));
      expect(cubit.canOpenOnlineReplay, isTrue);
    });

    test('whoever only watches marks nothing', () async {
      await show(12, viewer: .spectator);
      expect(cubit.canMarkMoment, isFalse);
    });

    test('its replay is seen from the own side, and leads on', () async {
      await show(31);
      replays.onGet = (_) async => Ok(replay([12]));
      expect(await cubit.openOnlineReplay(), isNull);
      expect(table().mode, TableMode.replay);
      expect(table().projectedState.viewer, ViewerRole.p2);
      expect(table().bottomHandle, 'Ben');
      expect(server.isConnected, isFalse);
      final point = cubit.replayCheckpoints().single;
      expect(point.replayStep, 12);
      expect(point.turn, at(12).turnNumber);
      expect(point.lifeOf(.p2), at(12).p2.life.length);

      cubit
        ..seekReplay(12)
        ..playFromHere();
      expect(table().isTry, isTrue);
      expect(table().topHandle, 'Ana (Bot)');
      await cubit.backToReplay();
      expect(table().replayStep, 12);
      expect(cubit.replayCheckpoints(), hasLength(1));
    });

    test('a replay that comes late does not replace the next match', () async {
      await show(31);
      final answer = Completer<ApiResult<MatchReplayResponse>>();
      replays.onGet = (_) => answer.future;
      final opened = cubit.openOnlineReplay();
      await cubit.joinOnlineMatch(matchId: 'online-2');
      await show(3);
      answer.complete(Ok(replay([])));
      expect(await opened, isNull);
      expect(table().mode, TableMode.online);
    });

    testWidgets('M sets a checkpoint and says whether it worked', (
      tester,
    ) async {
      await show(12);
      await pumpTable(tester, size: const Size(1920, 1080));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pumpAndSettle();
      expect(find.textContaining('Only you can see it'), findsOneWidget);

      replays.onSet = () async =>
          Err(ApiError(code: .conflict, message: 'There is no room for more.'));
      await tester.tap(_key('mark_moment'));
      await tester.pumpAndSettle();
      expect(
        find.text('No checkpoint was set. There is no room for more.'),
        findsOneWidget,
      );
    });

    testWidgets('Review Match says why it does not open, and can go again', (
      tester,
    ) async {
      await show(31);
      await pumpTable(tester, size: const Size(390, 844));
      await tester.tap(_key('watch_online_replay'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The replay did not open'), findsOneWidget);
      expect(table().mode, TableMode.online);

      replays.onGet = (_) async => Ok(replay([12]));
      await tester.tap(_key('watch_online_replay'));
      // The old stream closes outside of the test's clock.
      await tester.pump();
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      expect(_key('replay_bar'), findsOneWidget);
    });
  });

  for (final (size, brightness, seed) in const [
    (Size(320, 568), Brightness.light, 0xFF6B2D5C),
    (Size(390, 844), Brightness.dark, 0xFF0B6E4F),
    (Size(1280, 800), Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('a replay goes to a chosen checkpoint ($size)', (tester) async {
      final semantics = tester.ensureSemantics();
      await cubit.loadReplay(record: replay([12, 20]).record, viewer: .p1);
      await pumpTable(tester, size: size, brightness: brightness, seed: seed);
      await tester.ensureVisible(_key('replay_checkpoints'));
      await tester.tap(_key('replay_checkpoints'));
      await tester.pumpAndSettle();
      expect(find.text('Go to which checkpoint?'), findsOneWidget);
      expect(
        find.textContaining('Checkpoint 2 · turn ${at(20).turnNumber}'),
        findsOneWidget,
      );
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tester.tap(_key('checkpoint_1'));
      await tester.pumpAndSettle();
      expect(table().replayStep, 20);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('one checkpoint needs no choice, and none has no button', (
    tester,
  ) async {
    await cubit.loadReplay(record: replay([12]).record, viewer: .p1);
    await pumpTable(tester);
    await tester.tap(_key('replay_checkpoints'));
    await tester.pumpAndSettle();
    expect(table().replayStep, 12);

    await cubit.loadReplay(record: record, viewer: .p1);
    await tester.pumpAndSettle();
    expect(_key('replay_checkpoints'), findsNothing);
  });

  test('the checkpoints of a match against the bot stay in its replay, '
      'also in a copy and in the kept log', () async {
    final logs = MatchLogStore(MemoryAppStorage());
    final solo = TableCubit(catalog: catalog, matchLogs: logs);
    addTearDown(solo.close);
    await solo.startSoloBot(playerDeck: buildStarterDeck(.red), seed: 7);
    expect(solo.markMoment(), isTrue);
    final step = solo.localReplayRecord!.actions.length;
    await solo.concede();
    // This one is only for a report.
    expect(solo.markMoment(), isTrue);
    expect(solo.buildLocalReplay()!.checkpoints, [step]);
    expect(logs.loadAll().single.replay.checkpoints, [step]);

    await solo.openLocalReplay();
    expect(solo.replayCheckpoints().single.replayStep, step);
  });
}

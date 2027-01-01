import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  Future<TableCubit> watch(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cubit = TableCubit(catalog: buildDefaultCorsairCatalog());
    addTearDown(cubit.close);
    await tester.runAsync(
      () => cubit.watchBots(
        p1: BotPlayer(deck: buildStarterDeck(.red)),
        p2: BotPlayer(deck: buildStarterDeck(.blue)),
        p1Handle: 'Red Raiders (EX01-001)',
        p2Handle: 'Blue Wardens (EX01-025)',
        seed: 7,
      ),
    );
    cubit.pauseReplay();
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        brightness: brightness,
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(
            reviewBuilder: (_, _, {required isCompact}) =>
                const Text('The review'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('the buttons go by one step and by one turn', (tester) async {
    final cubit = await watch(tester);
    expect(find.text('Step 0'), findsOneWidget);
    await tap(tester, 'corsair_replay_next');
    expect(find.text('Step 1'), findsOneWidget);
    await tap(tester, 'corsair_replay_next_turn');
    await tap(tester, 'corsair_replay_next_turn');
    expect(table(cubit).projectedState.turnNumber, 2);
    final step = table(cubit).replayStep!;
    await tap(tester, 'corsair_replay_prev');
    expect(table(cubit).replayStep, step - 1);
    await tap(tester, 'corsair_replay_prev_turn');
    expect(table(cubit).projectedState.turnNumber, 1);
    await tap(tester, 'corsair_replay_start');
    expect(table(cubit).replayStep, 0);
    // The newest step that is known, not the end of the match.
    await tap(tester, 'corsair_replay_end');
    expect(table(cubit).replayStep, step);
    expect(table(cubit).replayGoesOn, isTrue);
  });

  testWidgets('each hand lies next to its own board', (tester) async {
    final cubit = await watch(tester);
    final p1 = _key('corsair_open_hand_p1');
    final p2 = _key('corsair_open_hand_p2');
    int cards(Finder hand) => tester
        .widgetList(
          find.descendant(of: hand, matching: find.byType(BoardCardTile)),
        )
        .length;

    for (var i = 0; i < 6; i++) {
      final ProjectedGameState(p1: red, p2: blue) = table(cubit).projectedState;
      expect(cards(p1), red.handCount);
      expect(cards(p2), blue.handCount);
      cubit.stepReplayTurn();
      await tester.pumpAndSettle();
    }
    expect(tester.getTopLeft(p2).dy, lessThan(tester.getTopLeft(p1).dy));

    for (final (view, hands) in const [
      ('p1', (1, 0)),
      ('p2', (0, 1)),
      ('spectator', (0, 0)),
      ('both', (1, 1)),
    ]) {
      await tap(tester, 'corsair_replay_viewer_$view');
      expect((p1.evaluate().length, p2.evaluate().length), hands);
      for (final other in const ['p1', 'p2', 'spectator', 'both']) {
        expect(
          tester
              .widget<RealmChip>(_key('corsair_replay_viewer_$other'))
              .selected,
          other == view,
        );
      }
    }

    final card = table(cubit).projectedState.p2.visibleHand!.first;
    await tap(tester, 'corsair_open_hand_${card.instanceId}');
    expect(_key('corsair_card_inspector_dialog'), findsOneWidget);
  });

  for (final size in const [
    Size(1920, 1080),
    Size(1920, 940),
    Size(1280, 800),
    Size(1366, 768),
  ]) {
    testWidgets('no part of the table is cut off at $size', (tester) async {
      final cubit = await watch(tester, size: size);
      void expectWhole(String when) {
        final scroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: _key('corsair_drop_zone'),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(scroll.position.maxScrollExtent, 0, reason: when);
      }

      Future<void> expectAllViewsWhole(String when) async {
        for (final view in const ['p1', 'p2', 'spectator', 'both']) {
          await tap(tester, 'corsair_replay_viewer_$view');
          expectWhole('$when, $view');
        }
      }

      await expectAllViewsWhole('at the start');
      while (table(cubit).replayGoesOn) {
        cubit.stepReplayTurn();
      }
      await tester.pumpAndSettle();
      // The review takes some of the width.
      expect(find.text('The review'), findsOneWidget);
      await expectAllViewsWhole('at the end');
      // So it is in a replay of any other match.
      final record = table(cubit).replayRecord!;
      await tester.runAsync(
        () => cubit.loadReplay(
          record: record,
          viewer: .p1,
          initialStep: record.actions.length,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('The review'), findsOneWidget);
      await expectAllViewsWhole('in another replay');
    });
  }

  testWidgets('an empty hand says so', (tester) async {
    final cubit = await watch(tester);
    while (table(cubit).replayGoesOn &&
        table(cubit).projectedState.p1.handCount > 0 &&
        table(cubit).projectedState.p2.handCount > 0) {
      cubit.stepReplay(1);
    }
    final ProjectedGameState(:p1, :p2) = table(cubit).projectedState;
    expect(p1.handCount * p2.handCount, 0);
    await tester.pumpAndSettle();
    expect(find.text('Hand is empty'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('play and pause', (tester) async {
    final cubit = await watch(tester);
    await tester.tap(_key('corsair_replay_play_pause'));
    await tester.pump();
    expect(table(cubit).replayPlaying, isTrue);
    await tester.pump(cubit.replayStepInterval);
    expect(table(cubit).replayStep, 1);
    // The next one comes once the cards of this one are there.
    for (var i = 0; i < 40 && table(cubit).replayStep == 1; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(table(cubit).replayStep, 2);
    await tester.tap(_key('corsair_replay_play_pause'));
    await tester.pumpAndSettle();
    await tester.pump(cubit.replayStepInterval * 4);
    expect(table(cubit).replayStep, 2);
  });

  testWidgets('the arrow keys do the same', (tester) async {
    final cubit = await watch(tester);
    Future<void> press(LogicalKeyboardKey key, {bool shift = false}) async {
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    await press(.arrowRight);
    expect(table(cubit).replayStep, 1);
    await press(.arrowRight, shift: true);
    expect(table(cubit).projectedState.turnNumber, 1);
    final start = table(cubit).replayStep!;
    await press(.arrowRight);
    await press(.arrowRight);
    await press(.arrowLeft);
    expect(table(cubit).replayStep, start + 1);
    await press(.arrowLeft, shift: true);
    expect(table(cubit).replayStep, start);
  });

  testWidgets('says who won, and only then has a review', (tester) async {
    final cubit = await watch(tester);
    await tap(tester, 'corsair_replay_next_turn');
    expect(find.text('The review'), findsNothing);
    while (table(cubit).replayGoesOn) {
      cubit.stepReplayTurn();
    }
    await tester.pumpAndSettle();
    final TableActive(:projectedState, :handleOf, :replayTotalSteps) = table(
      cubit,
    );
    expect(
      find.textContaining('Winner: ${handleOf(projectedState.winner!)}'),
      findsOneWidget,
    );
    expect(
      find.text('Step $replayTotalSteps / $replayTotalSteps'),
      findsOneWidget,
    );
    expect(find.text('The review'), findsOneWidget);
    // It tells what was in a hand.
    cubit.setReplayViewer(.spectator);
    await tester.pumpAndSettle();
    expect(find.text('The review'), findsNothing);
    cubit.setReplayViewer(.p2);
    await tester.pumpAndSettle();
    expect(find.text('The review'), findsOneWidget);
    expect(
      tester.widget<RealmButton>(_key('corsair_replay_next_turn')).onPressed,
      isNull,
    );
  });

  for (final (size, textScale, brightness, color) in const [
    (Size(390, 844), 1.0, Brightness.light, 0xFF6B2D5C),
    (Size(1280, 800), 1.0, Brightness.dark, 0xFF0E6BA8),
    (Size(320, 568), 1.0, Brightness.light, 0xFF0E6BA8),
    (Size(844, 390), 2.0, Brightness.dark, 0xFF6B2D5C),
  ]) {
    testWidgets('fits $size with text x$textScale in ${brightness.name}', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final cubit = await watch(
        tester,
        size: size,
        textScale: textScale,
        brightness: brightness,
        color: color,
      );
      for (var i = 0; i < 5; i++) {
        cubit.stepReplayTurn();
      }
      for (final (viewer, isOpen) in const [
        (ViewerRole.spectator, true),
        (ViewerRole.p1, false),
        (ViewerRole.spectator, false),
      ]) {
        cubit.setReplayViewer(viewer, openHands: isOpen);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(
          (await controlsOutOfReach(tester.pumpAndSettle))
              .where((name) => name.contains('replay')),
          isEmpty,
        );
      }
      handle.dispose();
    });
  }
}

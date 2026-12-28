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

  testWidgets('play and pause', (tester) async {
    final cubit = await watch(tester);
    await tester.tap(_key('corsair_replay_play_pause'));
    await tester.pump();
    expect(table(cubit).replayPlaying, isTrue);
    await tester.pump(cubit.replayStepInterval);
    await tester.pump(cubit.replayStepInterval);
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
      cubit.setReplayViewer(.p1);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(
        (await controlsOutOfReach(tester.pumpAndSettle))
            .where((name) => name.contains('replay')),
        isEmpty,
      );
      handle.dispose();
    });
  }
}

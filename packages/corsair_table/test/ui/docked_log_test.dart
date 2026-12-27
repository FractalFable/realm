import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  Future<TableCubit> pump(
    WidgetTester tester,
    Size size, {
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
  }) async {
    final cubit = TableCubit(catalog: buildStarterCatalog());
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red), seed: 5);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  Future<void> answerPrompt(TableCubit cubit) async {
    final prompt = (cubit.state as TableActive).projectedState.pendingPrompt;
    await cubit.submitAction(switch (prompt) {
      VisiblePrompt(prompt: ChooseTurnOrderPrompt()) =>
        const ChooseTurnOrderAction(goFirst: true),
      _ => const MulliganAction(keepHand: true),
    });
  }

  for (final (brightness, color) in [
    (Brightness.light, 0xFF6B2D5C),
    (Brightness.dark, 0xFF1D4ED8),
  ]) {
    testWidgets('on a wide $brightness screen the log is beside the table and '
        'goes on', (tester) async {
      final cubit = await pump(
        tester,
        const Size(1440, 900),
        brightness: brightness,
        color: color,
      );
      expect(_key('corsair_action_log_sheet'), findsNothing);
      await tester.tap(_key('corsair_combat_log'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_key('corsair_action_log_sheet'), findsOneWidget);
      // The table made room, and nothing is over it.
      final sheet = tester.getRect(_key('corsair_action_log_sheet'));
      for (final life in _key('corsair_life_column').evaluate()) {
        expect(
          tester.getRect(find.byWidget(life.widget)).overlaps(sheet),
          isFalse,
        );
      }
      expect(
        tester.getRect(_key('corsair_trash_p1')).right,
        lessThanOrEqualTo(sheet.left),
      );
      expect(
        tester.getRect(_key('corsair_end_turn')).left,
        greaterThanOrEqualTo(sheet.right),
      );

      await answerPrompt(cubit);
      await answerPrompt(cubit);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('You kept the opening hand: '),
        findsOneWidget,
      );
      expect(find.textContaining('Goldfish drew '), findsWidgets);
      expect(find.textContaining('P1'), findsNothing);
      expect(find.textContaining('P2'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pumpAndSettle();
      expect(_key('corsair_action_log_sheet'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_action_log_close'));
      await tester.pumpAndSettle();
      expect(_key('corsair_action_log_sheet'), findsNothing);
    });
  }

  testWidgets('a long log opens at its end', (tester) async {
    final cubit = await pump(tester, const Size(1280, 800));
    await answerPrompt(cubit);
    await answerPrompt(cubit);
    for (var i = 0; i < 6; i++) {
      await cubit.endTurn();
    }
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_combat_log'));
    await tester.pumpAndSettle();
    final log = (cubit.state as TableActive).projectedState.log;
    expect(log.length, greaterThan(40));
    expect(
      find.text(
        log.last.textFor(p1Handle: 'You', p2Handle: 'Goldfish', you: .p1),
      ),
      findsWidgets,
    );
    expect(_key('corsair_log_jump_latest'), findsNothing);
  });

  testWidgets('an open log goes on to the newest entry, but not while the '
      'player reads further up', (tester) async {
    final cubit = await pump(tester, const Size(1280, 800));
    await tester.tap(_key('corsair_combat_log'));
    await tester.pumpAndSettle();
    await answerPrompt(cubit);
    await answerPrompt(cubit);
    for (var i = 0; i < 6; i++) {
      await cubit.endTurn();
      await tester.pumpAndSettle();
    }
    final scroll = tester
        .widget<ListView>(_key('corsair_action_log_list'))
        .controller!;
    expect(scroll.position.maxScrollExtent, greaterThan(600));
    expect(scroll.position.extentAfter, 0);

    await tester.drag(_key('corsair_action_log_list'), const Offset(0, 500));
    await tester.pumpAndSettle();
    // A little is enough.
    scroll.jumpTo(scroll.position.maxScrollExtent - 40);
    final before = scroll.offset;
    await cubit.endTurn();
    await tester.pumpAndSettle();
    expect(scroll.offset, before);

    // Also in the middle of going to the end.
    await tester.tap(_key('corsair_log_jump_latest'));
    await cubit.endTurn();
    await tester.pump();
    scroll.jumpTo(300);
    await tester.pumpAndSettle();
    expect(scroll.offset, 300);

    // A larger window can bring the end into view, too.
    scroll.jumpTo(scroll.position.maxScrollExtent - 40);
    await tester.pump();
    expect(_key('corsair_log_jump_latest'), findsOneWidget);
    tester.view.physicalSize = const Size(1280, 1000);
    await tester.pumpAndSettle();
    expect(_key('corsair_log_jump_latest'), findsNothing);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    scroll.jumpTo(300);
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_log_jump_latest'));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, 0);
  });

  testWidgets('on a phone the log lies above the table, and goes on too', (
    tester,
  ) async {
    final cubit = await pump(tester, const Size(390, 844));
    await tester.tap(_key('corsair_combat_log'));
    await tester.pumpAndSettle();
    expect(_key('corsair_action_log_sheet'), findsOneWidget);
    await answerPrompt(cubit);
    await answerPrompt(cubit);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Turn 1 started. It is your turn.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('corsair_action_log_sheet'), findsNothing);
  });
}

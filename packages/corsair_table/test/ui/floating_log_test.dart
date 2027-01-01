import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

/// Where the parts of the table are.
List<Rect> _table(WidgetTester tester) => [
  for (final name in [
    'corsair_drop_zone',
    'corsair_life_column',
    'corsair_trash_p1',
    'corsair_trash_p2',
    'corsair_end_turn',
  ])
    for (final part in _key(name).evaluate())
      tester.getRect(find.byWidget(part.widget)),
];

Matcher _contains(Rect inner) => predicate<Rect>(
  (page) => page.inflate(0.5).expandToInclude(inner) == page.inflate(0.5),
  'contains $inner',
);

void main() {
  Future<TableCubit> pump(
    WidgetTester tester,
    Size size, {
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
    AppStorage? storage,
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
        home: BlocProvider.value(
          value: cubit,
          child: GameTableScreen(storage: storage),
        ),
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
    testWidgets('on a wide $brightness screen the log is on top of the table, '
        'which stays as it is, and goes on', (tester) async {
      final cubit = await pump(
        tester,
        const Size(1440, 900),
        brightness: brightness,
        color: color,
      );
      expect(_key('corsair_action_log_sheet'), findsNothing);
      final before = _table(tester);
      await tester.tap(_key('corsair_combat_log'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_key('corsair_action_log_sheet'), findsOneWidget);
      expect(_table(tester), before);
      // What the player needs all the time is not below it.
      final leader = (cubit.state as TableActive).bottomBoard.leader.instanceId;
      for (final name in [
        'corsair_end_turn',
        'corsair_combat_log',
        'corsair_table_menu',
        'corsair_card_$leader',
      ]) {
        expect(_key(name).hitTestable(), findsOneWidget, reason: name);
      }

      await answerPrompt(cubit);
      await answerPrompt(cubit);
      await tester.pumpAndSettle();
      // The window has room for the latest entries, and the rest is above them.
      tester
          .widget<ListView>(_key('corsair_action_log_list'))
          .controller!
          .jumpTo(0);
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

  testWidgets('nothing else that opens during a match moves the table', (
    tester,
  ) async {
    final cubit = await pump(tester, const Size(1920, 1010));
    await answerPrompt(cubit);
    await answerPrompt(cubit);
    await tester.pumpAndSettle();
    final before = _table(tester);
    for (final open in ['corsair_table_menu', 'corsair_shortcuts_help']) {
      await tester.tap(_key(open));
      await tester.pumpAndSettle();
      expect(_table(tester), before, reason: open);
    }
  });

  testWidgets('the window of the log is moved and resized, stays on the page, '
      'and is there again next time', (tester) async {
    final storage = MemoryAppStorage();
    await pump(tester, const Size(1920, 1010), storage: storage);
    Rect window() => tester.getRect(_key('corsair_window_log'));
    Future<void> drag(String name, Offset by) async {
      await tester.dragFrom(tester.getCenter(_key(name)), by, kind: .mouse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tester.tap(_key('corsair_combat_log'));
    await tester.pumpAndSettle();
    final first = window();
    final before = _table(tester);
    await drag('corsair_window_title_log', const Offset(-300, 200));
    expect(window().width, closeTo(first.width, 0.1));
    expect(window().height, closeTo(first.height, 0.1));
    expect(window().left, closeTo(first.left - 300, 1));
    expect(window().top, closeTo(first.top + 200, 1));

    final moved = window();
    await drag('corsair_window_log_1.0_1.0', const Offset(60, 40));
    expect(window().topLeft.dx, closeTo(moved.left, 1));
    expect(window().topLeft.dy, closeTo(moved.top, 1));
    expect(window().width, closeTo(moved.width + 60, 1));
    expect(window().height, closeTo(moved.height + 40, 1));
    // The opposite corner stays, also where it can get no smaller.
    final large = window();
    await drag('corsair_window_log_-1.0_-1.0', const Offset(900, 900));
    expect(window().right, closeTo(large.right, 1));
    expect(window().bottom, closeTo(large.bottom, 1));
    expect(window().width, closeTo(300, 0.1));
    expect(window().height, closeTo(300, 0.1));

    await drag('corsair_window_title_log', const Offset(5000, 5000));
    expect(window().right, closeTo(1920, 1));
    expect(window().bottom, closeTo(1010, 1));
    expect(_table(tester), before);

    // On a smaller page it is at the same edge.
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpAndSettle();
    expect(window().right, closeTo(1280, 1));
    expect(window().bottom, closeTo(800, 1));

    await tester.pumpWidget(const SizedBox());
    await pump(tester, const Size(1920, 1010), storage: storage);
    await tester.tap(_key('corsair_combat_log'));
    await tester.pumpAndSettle();
    expect(window().right, closeTo(1920, 1));
    expect(window().width, closeTo(300, 0.1));
    expect(window().height, closeTo(300, 0.1));
  });

  for (final kept in ['', 'x,y', '2,0,300,300', '0,0,NaN,300', '0,0,9e9,9e9']) {
    testWidgets('a window kept as "$kept" is on the page', (tester) async {
      final storage = MemoryAppStorage()..write('window.log', kept);
      await pump(tester, const Size(1280, 800), storage: storage);
      await tester.tap(_key('corsair_combat_log'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final window = tester.getRect(_key('corsair_window_log'));
      expect(Offset.zero & const Size(1280, 800), _contains(window));
      expect(_key('corsair_action_log_close').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('while a card is dragged, what is below the log can be seen', (
    tester,
  ) async {
    final cubit = await pump(tester, const Size(1920, 1010));
    await answerPrompt(cubit);
    await answerPrompt(cubit);
    await tester.tap(_key('corsair_combat_log'));
    await tester.pumpAndSettle();
    double opacity() => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: _key('corsair_window_log'),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(opacity(), 1);
    while ((cubit.state as TableActive).legalHints!.playableHandIds.isEmpty) {
      await cubit.endTurn();
      await tester.pumpAndSettle();
    }
    final playable =
        (cubit.state as TableActive).legalHints!.playableHandIds.first;
    final card = await tester.startGesture(
      tester.getCenter(_key('corsair_hand_$playable')),
      kind: .mouse,
    );
    await card.moveBy(const Offset(0, -60));
    await card.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(opacity(), lessThan(0.5));
    expect(_key('corsair_action_log_close').hitTestable(), findsNothing);
    await card.moveTo(tester.getCenter(_key('corsair_combat_log')));
    await card.up();
    await tester.pumpAndSettle();
    expect(opacity(), 1);
  });

  testWidgets(
    'the large card below the pointer is on top of the log, whichever '
    'comes first',
    (tester) async {
      final cubit = await pump(tester, const Size(1920, 1010));
      await answerPrompt(cubit);
      await answerPrompt(cubit);
      await tester.pumpAndSettle();
      // Over all of the page, so that they meet.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pumpAndSettle();
      await tester.dragFrom(
        tester.getCenter(_key('corsair_window_title_log')),
        const Offset(-500, 250),
      );
      await tester.pumpAndSettle();
      final hand = (cubit.state as TableActive).bottomBoard.visibleHand!;
      final mouse = await tester.createGesture(kind: .mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(
        tester.getCenter(_key('corsair_hand_${hand.first.instanceId}')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      void expectOnTop() {
        final card = tester.getRect(_key('corsair_card_preview'));
        final log = tester.getRect(_key('corsair_window_log'));
        expect(card.overlaps(log), isTrue);
        // What is painted later is on top.
        final painted = <RenderObject>[];
        void visit(RenderObject object) {
          painted.add(object);
          object.visitChildren(visit);
        }

        visit(tester.binding.rootElement!.renderObject!);
        expect(
          painted.indexOf(tester.renderObject(_key('corsair_card_preview'))),
          greaterThan(
            painted.indexOf(tester.renderObject(_key('corsair_window_log'))),
          ),
        );
      }

      expectOnTop();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pumpAndSettle();
      expect(_key('corsair_card_preview'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pumpAndSettle();
      expectOnTop();
    },
  );

  testWidgets('a long log opens at its end', (tester) async {
    final cubit = await pump(tester, const Size(1280, 800));
    await answerPrompt(cubit);
    await answerPrompt(cubit);
    for (var i = 0; i < 6; i++) {
      // Nobody can play before the start of a turn was seen.
      await tester.pumpAndSettle();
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

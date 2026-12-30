import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/cubit/coach_cubit.dart';
import 'package:corsair_table/src/ui/coach.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../fake_coach.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _line = 'corsair_coach_line';

/// What a coach says at a table that is shown.
void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final blue = buildStarterDeck(.blue);
  late MemoryAppStorage storage;
  late TableCubit table;
  late FakeCoach coach;

  TableActive shown() => table.state as TableActive;

  /// Plays like a bot until [isThere].
  Future<bool> playUntil(bool Function(GameState state) isThere) async {
    for (var i = 0; i < 200; i++) {
      final record = table.localReplayRecord!;
      final state = replayToStep(
        catalog,
        record,
        record.actions.length,
      ).valueOrNull!;
      if (state.isGameOver) return false;
      if (isThere(state)) return true;
      await table.submitAction(
        SoloBot(catalog).chooseAction(state, state.waitsFor!),
      );
    }
    return false;
  }

  Future<void> show(
    WidgetTester tester, {
    required bool Function(GameState state) at,
    Size size = const Size(1280, 720),
    double textScale = 1,
    Brightness brightness = .light,
    int brand = 0xFF00695C,
    bool isOn = true,
    bool hasCoach = true,
    DeckList? deck,
  }) async {
    storage = MemoryAppStorage();
    if (isOn) storage.write('coach', 'on');
    coach = FakeCoach();
    table = TableCubit(catalog: catalog);
    addTearDown(table.close);
    for (var seed = 1; ; seed++) {
      expect(seed, lessThan(40), reason: 'No match gets there.');
      await table.startSoloBot(
        playerDeck: deck ?? red,
        botDeck: blue,
        difficulty: .tactical,
        seed: seed,
      );
      if (await playUntil(at)) break;
    }
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: brand),
        brightness: brightness,
        home: BlocProvider.value(
          value: table,
          child: GameTableScreen(
            onBack: () {},
            storage: storage,
            openCoach: hasCoach ? (_) => coach : null,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  }

  /// Lets time pass, but not until all is still: what waits for the player
  /// never is.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  }

  bool isMainTurn(GameState state) =>
      state.phase == .main &&
      state.waitsFor == .p1 &&
      state.activePlayer == .p1 &&
      state.battle == null &&
      state.pendingPrompt == null &&
      state.turnNumber > 5 &&
      state.p1.hand.isNotEmpty &&
      state.p1.characters.isNotEmpty &&
      state.p2.characters.isNotEmpty;

  /// An attack of the Leader, with long names.
  CoachAdvice attack({bool isClear = false, double? winNow}) => CoachAdvice(
    isClear: isClear,
    winNow: winNow,
    ideas: [
      CoachIdea(
        action: DeclareAttackAction(
          attackerInstanceId: shown().bottomBoard.leader.instanceId,
          targetInstanceId: shown().topBoard.characters.first.instanceId,
        ),
        move:
            'attack Quartermaster of the Northern Watch (EX01-012) with '
            'Captain of the Long Red Coast (EX01-001)',
        chance: 0.62,
      ),
      CoachIdea(
        action: PlayCardAction(
          handInstanceId: shown().bottomBoard.visibleHand!.first.instanceId,
        ),
        move: 'play Deckhand (EX01-003)',
        chance: 0.6,
      ),
    ],
  );

  Future<void> say(WidgetTester tester, CoachAdvice? advice) async {
    coach.asked.last.answer.complete(advice);
    await settle(tester);
  }

  Iterable<Rect> cards(WidgetTester tester) => tester
      .elementList(find.byType(BoardCardTile))
      .map((card) => tester.getRect(find.byWidget(card.widget)));

  String textOf(WidgetTester tester) => tester
      .widgetList<RichText>(
        find.descendant(of: _key(_line), matching: find.byType(RichText)),
      )
      .map((text) => text.text.toPlainText())
      // The icon is a letter, too.
      .skip(1)
      .join(' ');

  for (final (size, textScale, brightness, brand) in const [
    (Size(320, 568), 1.0, Brightness.light, 0xFF00695C),
    (Size(280, 653), 1.0, Brightness.dark, 0xFFB71C1C),
    (Size(390, 844), 1.0, Brightness.dark, 0xFF00695C),
    (Size(390, 844), 2.0, Brightness.light, 0xFFB71C1C),
    (Size(667, 375), 1.0, Brightness.light, 0xFF00695C),
    (Size(844, 390), 1.6, Brightness.dark, 0xFFB71C1C),
    (Size(1024, 768), 1.0, Brightness.light, 0xFFB71C1C),
    (Size(1280, 720), 1.0, Brightness.dark, 0xFF00695C),
    (Size(1280, 720), 2.0, Brightness.light, 0xFF00695C),
    (Size(1920, 945), 1.0, Brightness.light, 0xFF00695C),
  ]) {
    testWidgets('fits a page of $size with text × $textScale', (tester) async {
      await show(
        tester,
        at: isMainTurn,
        size: size,
        textScale: textScale,
        brightness: brightness,
        brand: brand,
      );
      final before = cards(tester).toList();
      final place = tester.getRect(_key(_line));
      expect(textOf(tester), 'The coach is thinking.');
      await say(tester, attack());

      // Neither it nor any card moves when the answer comes.
      expect(tester.getRect(_key(_line)), place);
      expect(cards(tester), before);
      expect((Offset.zero & size).contains(place.topLeft), isTrue);
      expect(place.right, lessThanOrEqualTo(size.width));
      for (final card in before) {
        expect(card.deflate(1).overlaps(place), isFalse, reason: '$card');
      }
      expect(textOf(tester), contains('(EX01-001) 62% to win'));
      // The whole text is inside.
      final text = tester.getRect(
        find.descendant(of: _key(_line), matching: find.byType(RichText)).at(1),
      );
      expect(place.contains(text.topLeft), isTrue);
      expect(place.contains(text.bottomRight), isTrue);

      await tester.tap(_key(_line));
      await settle(tester);
      expect(_key('corsair_coach_dialog'), findsOneWidget);
      expect(find.text('play Deckhand (EX01-003)'), findsOneWidget);
    });
  }

  testWidgets('says how sure it is', (tester) async {
    for (final (advice, start, inDialog) in [
      (attack, 'Maybe: ', 'clearly the best'),
      (() => attack(isClear: true), 'Best: ', 'better than the others'),
      (() => attack(winNow: 0.8), 'Win now: ', 'about 80%'),
      (() => attack(winNow: 0.5), 'Maybe: ', 'about 50%'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await show(tester, at: isMainTurn);
      await say(tester, advice());
      expect(textOf(tester), contains(start));
      await tester.tap(_key(_line));
      await settle(tester);
      expect(find.textContaining(inDialog), findsOneWidget);
      expect(find.textContaining('can be wrong'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('corsair_coach_idea_0'),
          matching: find.text('62% to win'),
        ),
        findsOneWidget,
      );
      await tester.tap(_key('corsair_coach_close'));
      await settle(tester);
      expect(_key('corsair_coach_dialog'), findsNothing);
    }
  });

  testWidgets('marks only the cards of its first idea', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, at: isMainTurn);
    final first = attack().best.cards;
    Set<String> marked() => {
      for (final tile in tester.widgetList<BoardCardTile>(
        find.byType(BoardCardTile),
      ))
        if (tile.isIdea) tile.instance!.instanceId,
    };
    expect(marked(), isEmpty);
    await say(tester, attack());
    expect(marked(), first);
    expect(
      find.bySemanticsLabel(RegExp('idea of the coach')),
      findsNWidgets(2),
    );

    // As soon as the player does something else, it is about the past.
    await table.endTurn();
    await tester.pump();
    expect(marked(), isEmpty);
    handle.dispose();
  });

  for (final (size, isInMenu) in const [
    (Size(390, 844), true),
    (Size(667, 375), true),
    (Size(1280, 720), false),
  ]) {
    testWidgets('can be turned on and off at any time on $size', (
      tester,
    ) async {
      Future<void> toggle() async {
        if (isInMenu) {
          await tester.tap(_key('corsair_table_menu'));
          await settle(tester);
        }
        await tester.tap(_key('corsair_coach'));
        await settle(tester);
      }

      await show(tester, at: isMainTurn, size: size, isOn: false);
      final before = cards(tester).toList();
      expect(_key(_line), findsNothing);
      expect(coach.asked, isEmpty);
      await toggle();
      expect(textOf(tester), 'The coach is thinking.');
      await say(tester, attack());
      await toggle();
      expect(_key(_line), findsNothing);
      expect(coach.isClosed, isTrue);
      expect(cards(tester), before);
      expect(storage.read('coach'), 'off');
      await toggle();
      await tester.tap(_key(_line));
      await settle(tester);
      await tester.tap(_key('corsair_coach_off'));
      await settle(tester);
      expect(_key(_line), findsNothing);
    });
  }

  for (final size in const [Size(390, 844), Size(667, 375), Size(1280, 720)]) {
    testWidgets('stays in sight beside a panel on $size', (tester) async {
      await show(
        tester,
        size: size,
        deck: buildEx02StarterDeck(),
        at: (state) =>
            state.waitsFor == .p1 && state.pendingPrompt is LifeTriggerPrompt,
      );
      expect(_key('corsair_card_panel'), findsOneWidget);
      await say(tester, adviceTo('add the card to your hand'));
      expect(_key(_line).hitTestable(), findsOneWidget);
      expect(textOf(tester), contains('add the card to your hand'));

      // Also while the player looks at the table below it.
      await tester.tap(_key('corsair_panel_toggle'));
      await settle(tester);
      expect(_key('corsair_card_panel'), findsNothing);
      expect(_key(_line).hitTestable(), findsOneWidget);
      expect(textOf(tester), contains('add the card to your hand'));
      final toggle = tester.getRect(_key('corsair_panel_toggle'));
      expect(tester.getRect(_key(_line)).overlaps(toggle), isFalse);
    });
  }

  for (final size in const [Size(1024, 768), Size(1280, 720)]) {
    testWidgets('leaves the question of a battle its room on $size', (
      tester,
    ) async {
      final widths = <double>[];
      for (final isOn in [false, true]) {
        await tester.pumpWidget(const SizedBox());
        await show(
          tester,
          size: size,
          isOn: isOn,
          at: (state) =>
              state.waitsFor == .p1 && state.battle?.step == .counter,
        );
        widths.add(tester.getRect(_key('corsair_battle_banner')).width);
      }
      await say(tester, adviceTo('do not counter'));
      expect(_key(_line).hitTestable(), findsOneWidget);
      final line = tester.getRect(_key(_line));
      final battle = tester.getRect(_key('corsair_battle_banner'));
      expect(line.overlaps(battle), isFalse);
      expect(line.width, greaterThan(200));
      // It can get a little smaller, but not half as large.
      expect(widths.last, greaterThan(widths.first * 0.75), reason: '$widths');
    });
  }

  for (final (size, textScale) in const [
    (Size(700, 600), 1.0),
    (Size(700, 600), 1.3),
    (Size(1024, 768), 1.0),
    (Size(1280, 720), 1.0),
    (Size(1920, 945), 1.0),
  ]) {
    testWidgets(
      'gives way to a message in a battle on $size with text × $textScale',
      (tester) async {
        await show(
          tester,
          size: size,
          textScale: textScale,
          at: (state) =>
              state.waitsFor == .p1 && state.battle?.step == .counter,
        );
        await say(tester, adviceTo('do not counter'));
        Rect battle() => tester.getRect(_key('corsair_battle_banner'));
        final battleBefore = battle();
        final lineBefore = tester.getRect(_key(_line));
        await table.submitAction(
          const PlayCardAction(handInstanceId: 'nothing'),
        );
        await settle(tester);
        final error = tester.getRect(_key('corsair_error_banner'));
        final natural = tester.getSize(_key('corsair_error_banner')).width;
        expect(error.width / natural, greaterThan(0.95));
        expect(error.right, lessThan(battleBefore.left));
        expect(battle(), battleBefore);
        await tester.tap(_key('corsair_dismiss_error'));
        await settle(tester);
        expect(_key('corsair_error_banner'), findsNothing);
        expect(battle(), battleBefore);
        expect(tester.getRect(_key(_line)), lineBefore);
      },
    );
  }

  testWidgets('is there without an end where its words have no room', (
    tester,
  ) async {
    await show(tester, at: isMainTurn);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        home: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: table),
            BlocProvider(
              create: (_) => CoachCubit(
                table: table,
                open: (_) => coach,
                storage: storage,
              ),
            ),
          ],
          child: Center(
            child: SizedBox(width: 58, child: CoachLine(table: shown())),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(_key(_line), findsOneWidget);
  });

  testWidgets('says so if it fails, and when the match is over', (
    tester,
  ) async {
    await show(tester, at: isMainTurn);
    coach.asked.last.answer.completeError(StateError('broken'));
    await settle(tester);
    expect(textOf(tester), 'The coach has no advice for this one.');
    await table.concede();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(textOf(tester), 'The match is over.');
  });

  testWidgets('is nowhere in an app without it', (tester) async {
    await show(tester, at: isMainTurn, hasCoach: false);
    expect(_key('corsair_coach'), findsNothing);
    expect(find.byType(CoachLine), findsNothing);
  });
}

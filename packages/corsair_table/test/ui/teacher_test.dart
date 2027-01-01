import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../fake_coach.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

const _line = 'corsair_coach_line';
const _note = 'corsair_teacher_note';

/// What a teacher says at the table of a lesson.
void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final blue = buildStarterDeck(.blue);
  late MemoryAppStorage storage;
  late TableCubit table;
  late FakeCoach coach;

  setUp(() => storage = MemoryAppStorage());

  GameState now() {
    final record = table.localReplayRecord!;
    return replayToStep(catalog, record, record.actions.length).valueOrNull!;
  }

  Future<void> act() async {
    final state = now();
    await table.submitAction(
      SoloBot(catalog).chooseAction(state, state.waitsFor!),
    );
  }

  Future<bool> playUntil(bool Function(GameState state) isThere) async {
    for (var i = 0; i < 200 && !now().isGameOver; i++) {
      if (isThere(now())) return true;
      await act();
    }
    return false;
  }

  /// Lets time pass, but not until all is still: what waits for the player
  /// never is.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    if ((table.state as TableActive).isTurnStarting) {
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(tester.takeException(), isNull);
  }

  Future<void> show(
    WidgetTester tester, {
    bool Function(GameState state)? at,
    LessonHelp? lesson = .showsMoves,
    Size size = const Size(1280, 720),
    double textScale = 1,
    Brightness brightness = .light,
    int brand = 0xFF00695C,
    String matchId = 'red/0/0',
    DeckList? deck,
  }) async {
    await tester.pumpWidget(const SizedBox());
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
        matchId: matchId,
      );
      if (at == null || await playUntil(at)) break;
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
            lesson: lesson,
            openCoach: (_) => coach,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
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

  String textOf(WidgetTester tester, String name) => tester
      .widgetList<RichText>(
        find.descendant(of: _key(name), matching: find.byType(RichText)),
      )
      .map((text) => text.text.toPlainText())
      .join(' ');

  Future<void> say(WidgetTester tester, CoachAdvice advice) async {
    coach.asked.last.answer.complete(advice);
    await settle(tester);
  }

  /// The best move is [first], and [other] is there, too.
  CoachAdvice advice(
    GameAction first, {
    GameAction other = const EndMainPhaseAction(),
    bool isClear = false,
  }) => CoachAdvice(
    isClear: isClear,
    ideas: [
      CoachIdea(
        action: first,
        move:
            'attack Quartermaster of the Northern Watch (EX01-012) with '
            'Captain of the Long Red Coast (EX01-001)',
        chance: 0.6,
        why:
            '6000 beats 5000, so it takes 1 of their 4 Life. They need +2000 '
            'to stop it.',
      ),
      CoachIdea(action: other, move: 'end the turn', chance: 0.5),
    ],
  );

  for (final (size, textScale, brightness, brand) in const [
    (Size(320, 568), 1.0, Brightness.light, 0xFF00695C),
    (Size(280, 653), 1.0, Brightness.dark, 0xFFB71C1C),
    (Size(390, 844), 1.0, Brightness.dark, 0xFF00695C),
    (Size(390, 844), 2.0, Brightness.light, 0xFFB71C1C),
    (Size(667, 375), 1.0, Brightness.light, 0xFF00695C),
    (Size(844, 390), 1.6, Brightness.dark, 0xFFB71C1C),
    (Size(1024, 768), 1.0, Brightness.light, 0xFFB71C1C),
    (Size(1280, 720), 1.0, Brightness.dark, 0xFF00695C),
    (Size(1280, 720), 1.3, Brightness.dark, 0xFF00695C),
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
      List<Rect> cards() => [
        for (final card in tester.elementList(find.byType(BoardCardTile)))
          tester.getRect(find.byWidget(card.widget)),
      ];
      final before = cards();
      final page = Offset.zero & size;
      final place = tester.getRect(_key(_line));
      final note = tester.getRect(_key(_note));
      expect(page.expandToInclude(note), page);
      expect(page.expandToInclude(place), page);
      expect(note.overlaps(place), isFalse);
      expect(_key('corsair_teacher_note_close').hitTestable(), findsOneWidget);
      await say(tester, advice(const EndMainPhaseAction()));

      // Nothing moves for the answer, or when the note is closed.
      expect(tester.getRect(_key(_line)), place);
      for (final card in before) {
        expect(card.deflate(1).overlaps(place), isFalse, reason: '$card');
      }
      expect(textOf(tester, _line), contains('(EX01-001).'));
      expect(textOf(tester, _line), contains('They need +2000'));
      final text = tester.getRect(
        find.descendant(of: _key(_line), matching: find.byType(RichText)).at(1),
      );
      expect(place.expandToInclude(text), place);
      await tester.tap(_key('corsair_teacher_note_close'));
      await settle(tester);
      expect(_key(_note), findsNothing);
      expect(cards(), before);

      await tester.tap(_key(_line));
      await settle(tester);
      expect(find.text('Your Teacher'), findsOneWidget);
      expect(find.text('How a turn works'), findsOneWidget);
      expect(find.textContaining('6000 beats 5000'), findsWidgets);
    });
  }

  for (final size in const [
    Size(390, 844),
    Size(1024, 768),
    Size(1280, 720),
    Size(1920, 945),
  ]) {
    testWidgets('covers no question on $size', (tester) async {
      await show(
        tester,
        size: size,
        deck: buildEx02StarterDeck(),
        at: (state) =>
            state.waitsFor == .p1 && state.pendingPrompt is LifeTriggerPrompt,
      );
      final panel = tester.getRect(_key('corsair_card_panel'));
      // On a phone there is only room for the question.
      final isPhone = size.width < 600;
      expect(_key(_note), isPhone ? findsNothing : findsOneWidget);
      if (!isPhone) {
        expect(tester.getRect(_key(_note)).overlaps(panel), isFalse);
      }
      await say(tester, advice(const EndMainPhaseAction()));
      await tester.tap(_key(_line));
      await settle(tester);
      expect(find.text('Your Life helps you'), findsWidgets);
    });
  }

  testWidgets('explains each thing once, and one for each decision', (
    tester,
  ) async {
    final told = <String>[];
    String? shown(WidgetTester tester) => _key(_note).evaluate().isEmpty
        ? null
        : tester
              .widgetList<Text>(
                find.descendant(of: _key(_note), matching: find.byType(Text)),
              )
              .first
              .data;

    await show(tester, lesson: .fromTheStart);
    for (var i = 0; i < 150 && !now().isGameOver; i++) {
      if (shown(tester) case final title?) {
        told.add(title);
        // Every other one is left open while the player goes on.
        if (told.length.isEven) {
          await tester.tap(_key('corsair_teacher_note_close'));
          await settle(tester);
          expect(shown(tester), isNull);
        }
      }
      await act();
      await settle(tester);
    }
    expect(told.toSet(), hasLength(told.length));
    expect(
      told,
      containsAllInOrder([
        'Your first cards',
        'How a turn works',
        'You can attack',
      ]),
    );
    expect(told, contains('You are attacked'));
    expect(shown(tester), isNull);

    // Not again in the next lesson, but in the first one from the beginning.
    await show(tester, matchId: 'red/1/1');
    await playUntil((state) => state.pendingPrompt is MulliganPrompt);
    await settle(tester);
    expect(shown(tester), isNull);
    await show(tester, lesson: .fromTheStart, matchId: 'red/0/2');
    await playUntil((state) => state.pendingPrompt is MulliganPrompt);
    await settle(tester);
    expect(shown(tester), 'Your first cards');
    // What was not closed is still there after a reload.
    await show(tester, lesson: .fromTheStart, matchId: 'red/0/2');
    await playUntil((state) => state.pendingPrompt is MulliganPrompt);
    await settle(tester);
    expect(shown(tester), 'Your first cards');
    await tester.tap(_key('corsair_teacher_note_close'));
    await show(tester, lesson: .fromTheStart, matchId: 'red/0/2');
    await playUntil((state) => state.pendingPrompt is MulliganPrompt);
    await settle(tester);
    expect(shown(tester), isNull);
  });

  testWidgets('lets the player think first, and tells its idea on request', (
    tester,
  ) async {
    await show(tester, at: isMainTurn, lesson: .letsThink);
    bool isMarked() => tester
        .widgetList<BoardCardTile>(find.byType(BoardCardTile))
        .any((tile) => tile.isIdea);
    final attack = DeclareAttackAction(
      attackerInstanceId: now().p1.leader.instanceId,
      targetInstanceId: now().p2.leader.instanceId,
    );
    expect(textOf(tester, _line), contains('What would you do?'));
    await say(tester, advice(attack));
    expect(textOf(tester, _line), contains('What would you do?'));
    expect(isMarked(), isFalse);
    await tester.tap(_key(_line));
    await settle(tester);
    expect(textOf(tester, _line), contains('Maybe attack'));
    expect(isMarked(), isTrue);
    expect(find.text('Your Teacher'), findsNothing);

    // Who asks before it is ready gets the idea as soon as it is.
    await act();
    await settle(tester);
    if (coach.asked.last.answer.isCompleted) return;
    await tester.tap(_key(_line));
    await settle(tester);
    expect(textOf(tester, _line), contains('Let me think.'));
    await say(tester, advice(const EndMainPhaseAction(), isClear: true));
    expect(textOf(tester, _line), contains('I would attack'));
  });

  for (final (name, isBest, isClear, isAsked, says) in const [
    ('the same', true, false, false, 'Good move!'),
    ('one that is as good', false, false, false, 'as good as my own'),
    ('one that is worse', false, true, false, 'I would have chosen this'),
    ('what it was shown', true, true, true, null),
  ]) {
    testWidgets('says what it thinks of a move: $name', (tester) async {
      await show(tester, at: isMainTurn, lesson: .letsThink);
      const end = EndMainPhaseAction();
      final attack = DeclareAttackAction(
        attackerInstanceId: now().p1.leader.instanceId,
        targetInstanceId: now().p2.leader.instanceId,
      );
      await say(
        tester,
        isBest
            ? advice(end, other: attack, isClear: isClear)
            : advice(attack, isClear: isClear),
      );
      if (isAsked) {
        await tester.tap(_key(_line));
        await settle(tester);
      }
      await table.submitAction(end);
      await settle(tester);
      for (final other in const [
        'Good move!',
        'as good as my own',
        'I would have chosen this',
      ]) {
        expect(
          textOf(tester, _line),
          other == says ? contains(other) : isNot(contains(other)),
        );
      }
    });
  }

  testWidgets('is on in lessons only, and can be turned off for them', (
    tester,
  ) async {
    await show(tester, at: isMainTurn, lesson: null);
    expect(_key(_line), findsNothing);
    expect(_key(_note), findsNothing);

    await show(tester, at: isMainTurn);
    expect(_key(_note), findsOneWidget);
    final note = textOf(tester, _note);
    await tester.tap(_key('corsair_coach'));
    await settle(tester);
    expect(_key(_line), findsNothing);
    expect(_key(_note), findsNothing);
    expect(storage.read('coach'), isNull);
    await tester.tap(_key('corsair_coach'));
    await settle(tester);
    expect(textOf(tester, _note), note);
    await tester.tap(_key('corsair_coach'));
    await settle(tester);

    await show(tester, at: isMainTurn);
    expect(_key(_line), findsNothing);
    // What it had no time to explain comes when it is back.
    await tester.tap(_key('corsair_coach'));
    await settle(tester);
    expect(_key(_line), findsOneWidget);
    expect(_key(_note), findsOneWidget);
  });
}

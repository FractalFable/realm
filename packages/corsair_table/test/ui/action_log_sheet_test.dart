import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final sampleEntries = [
    const GameLogEntry(
      sequence: 1,
      turnNumber: 0,
      actor: .p1,
      type: 'matchStarted',
      message: 'P1 won the roll.',
    ),
    const GameLogEntry(
      sequence: 2,
      turnNumber: 1,
      actor: .p1,
      type: 'playCard',
      message: 'Alpha played Harbor Scout.',
    ),
    const GameLogEntry(
      sequence: 3,
      turnNumber: 1,
      actor: .p2,
      type: 'customUnknownKind',
      message: 'Beta triggered an unknown event.',
    ),
    const GameLogEntry(
      sequence: 4,
      turnNumber: 2,
      actor: .p2,
      type: 'attack',
      message: 'Beta Leader attacked Alpha Leader.',
    ),
  ];

  Future<void> pumpLog(
    WidgetTester tester, {
    required List<GameLogEntry> entries,
    PlayerSeat? viewerSeat = .p1,
    VoidCallback? onClose,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: ActionLogSheet(
            entries: entries,
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
            words: const GameWords(),
            viewerSeat: viewerSeat,
            onClose: onClose,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'groups entries by turn, filters mine/opponent/all, and falls back for unknown type',
    (tester) async {
      await pumpLog(tester, entries: sampleEntries);

      expect(_key('corsair_action_log_sheet'), findsOneWidget);
      expect(_key('corsair_log_turn_0'), findsOneWidget);
      expect(_key('corsair_log_turn_1'), findsOneWidget);
      expect(_key('corsair_log_turn_2'), findsOneWidget);
      expect(find.text('Setup'), findsWidgets);
      expect(find.text('Turn 1'), findsOneWidget);
      expect(find.text('Turn 2'), findsOneWidget);
      expect(find.text('Beta triggered an unknown event.'), findsOneWidget);

      await tester.tap(_key('corsair_log_filter_mine'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha played Harbor Scout.'), findsOneWidget);
      expect(find.text('Beta Leader attacked Alpha Leader.'), findsNothing);

      await tester.tap(_key('corsair_log_filter_opponent'));
      await tester.pumpAndSettle();
      expect(find.text('Beta Leader attacked Alpha Leader.'), findsOneWidget);
      expect(find.text('Alpha played Harbor Scout.'), findsNothing);

      await tester.tap(_key('corsair_log_filter_all'));
      await tester.pumpAndSettle();
      expect(find.text('4 events'), findsOneWidget);
    },
  );

  testWidgets('lets people copy the events of a turn as lines', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await pumpLog(tester, entries: sampleEntries);
    final mouse = await tester.startGesture(
      tester.getTopLeft(find.text('Alpha played Harbor Scout.')),
      kind: .mouse,
    );
    await tester.pump();
    await mouse.moveTo(
      tester.getBottomRight(find.text('Beta triggered an unknown event.')),
    );
    await tester.pump();
    await mouse.up();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final lines = copied!.split('\n');
    expect(lines, hasLength(3));
    expect(lines.first, 'Alpha played Harbor Scout.');
    expect(lines.last, 'Beta triggered an unknown event.');
  });

  testWidgets(
    'uses player handles when spectating and auto-scrolls to newest entry',
    (tester) async {
      final many = [
        for (var i = 0; i < 30; i++)
          GameLogEntry(
            sequence: i + 1,
            turnNumber: (i ~/ 3) + 1,
            actor: i.isEven ? .p1 : .p2,
            type: 'playCard',
            message: 'Event number ${i + 1}',
          ),
      ];

      await pumpLog(
        tester,
        entries: many,
        viewerSeat: null,
        size: const Size(390, 500),
      );

      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Event number 30'), findsOneWidget);
    },
  );

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets(
      'renders cleanly in ${brightness.name} seed=0x${seed.toRadixString(16)} at $size',
      (tester) async {
        await pumpLog(
          tester,
          entries: sampleEntries,
          brightness: brightness,
          seed: seed,
          size: size,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('renders structured kind label and target count when present', (
    tester,
  ) async {
    await pumpLog(
      tester,
      entries: const [
        GameLogEntry(
          sequence: 10,
          turnNumber: 3,
          actor: .p1,
          type: 'legacyCustom',
          kind: 'search',
          sourceInstanceId: 'card_1',
          targetInstanceIds: ['card_2', 'card_3'],
          message: 'Alpha searched top 5 cards.',
        ),
        GameLogEntry(
          sequence: 11,
          turnNumber: 3,
          actor: .p2,
          type: 'legacyCustom',
          kind: 'battle',
          message: 'Battle resolved.',
        ),
      ],
    );

    expect(find.text('Alpha searched top 5 cards.'), findsOneWidget);
    expect(find.text('Search · Alpha · #10 · 2 targets'), findsOneWidget);
    expect(find.text('Battle · Beta · #11'), findsOneWidget);
  });

  testWidgets('composes category and actor filters and clears them', (
    tester,
  ) async {
    const entries = [
      GameLogEntry(
        sequence: 1,
        turnNumber: 0,
        actor: .p1,
        type: 'mulligan',
        kind: 'matchLifecycle',
        message: 'Alpha kept opening hand.',
      ),
      GameLogEntry(
        sequence: 2,
        turnNumber: 1,
        actor: .p1,
        type: 'cardPlayed',
        kind: 'play',
        message: 'Alpha deployed Vanguard.',
      ),
      GameLogEntry(
        sequence: 3,
        turnNumber: 1,
        actor: .p1,
        type: 'energyAttached',
        kind: 'energy',
        message: 'Alpha attached 1 Energy.',
      ),
      GameLogEntry(
        sequence: 4,
        turnNumber: 2,
        actor: .p2,
        type: 'attackDeclared',
        kind: 'attack',
        message: 'Beta declared an attack.',
      ),
      GameLogEntry(
        sequence: 5,
        turnNumber: 2,
        actor: .p2,
        type: 'lifeTaken',
        kind: 'damage',
        message: 'Alpha took 1 damage.',
      ),
      GameLogEntry(
        sequence: 6,
        turnNumber: 2,
        actor: .p2,
        type: 'characterKo',
        kind: 'ko',
        message: 'Vanguard was KOed.',
      ),
      GameLogEntry(
        sequence: 7,
        turnNumber: 3,
        actor: .p1,
        type: 'abilityActivated',
        kind: 'ability',
        message: 'Alpha used leader ability.',
      ),
      GameLogEntry(
        sequence: 8,
        turnNumber: 3,
        actor: .p2,
        type: 'searchResolved',
        kind: 'search',
        message: 'Beta searched top 3 cards.',
      ),
      GameLogEntry(
        sequence: 9,
        turnNumber: 4,
        actor: .p2,
        type: 'matchEnded',
        kind: 'matchLifecycle',
        message: 'Beta won the match.',
      ),
    ];

    await pumpLog(tester, entries: entries, size: const Size(480, 1200));

    await tester.tap(_key('corsair_log_category_combat'));
    await tester.pumpAndSettle();
    expect(find.text('3 of 9'), findsOneWidget);
    expect(find.text('Beta declared an attack.'), findsOneWidget);
    expect(find.text('Alpha took 1 damage.'), findsOneWidget);
    expect(find.text('Vanguard was KOed.'), findsOneWidget);
    expect(find.text('Alpha deployed Vanguard.'), findsNothing);
    expect(find.text('Beta won the match.'), findsNothing);

    await tester.tap(_key('corsair_log_filter_mine'));
    await tester.pumpAndSettle();
    expect(find.text('0 of 9'), findsOneWidget);
    expect(find.text('No matching events.'), findsOneWidget);
    expect(_key('corsair_log_clear_filters'), findsOneWidget);

    await tester.tap(_key('corsair_log_clear_filters'));
    await tester.pumpAndSettle();
    expect(find.text('9 events'), findsOneWidget);
    expect(find.text('Alpha kept opening hand.'), findsOneWidget);
    expect(find.text('Beta won the match.'), findsOneWidget);

    await tester.tap(_key('corsair_log_category_plays'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 9'), findsOneWidget);
    expect(find.text('Alpha deployed Vanguard.'), findsOneWidget);
    expect(find.text('Alpha attached 1 Energy.'), findsOneWidget);
    expect(find.text('Alpha used leader ability.'), findsNothing);

    await tester.tap(_key('corsair_log_category_abilities'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 9'), findsOneWidget);
    expect(find.text('Alpha used leader ability.'), findsOneWidget);
    expect(find.text('Beta searched top 3 cards.'), findsOneWidget);
    expect(find.text('Alpha deployed Vanguard.'), findsNothing);
  });

  testWidgets('shows semantic icon tones, lifecycle labels, and turn counts', (
    tester,
  ) async {
    const entries = [
      GameLogEntry(
        sequence: 1,
        turnNumber: 0,
        actor: .p1,
        type: 'mulligan',
        kind: 'matchLifecycle',
        message: 'Alpha mulliganed.',
      ),
      GameLogEntry(
        sequence: 2,
        turnNumber: 1,
        actor: .p1,
        type: 'cardPlayed',
        kind: 'play',
        message: 'Alpha played Scout.',
      ),
      GameLogEntry(
        sequence: 3,
        turnNumber: 1,
        actor: .p2,
        type: 'attackDeclared',
        kind: 'attack',
        message: 'Beta attacked.',
      ),
      GameLogEntry(
        sequence: 4,
        turnNumber: 2,
        actor: .p2,
        type: 'lifeTaken',
        kind: 'damage',
        message: 'Alpha lost life.',
      ),
      GameLogEntry(
        sequence: 5,
        turnNumber: 2,
        actor: .p2,
        type: 'characterKo',
        kind: 'ko',
        message: 'Scout KOed.',
      ),
      GameLogEntry(
        sequence: 6,
        turnNumber: 2,
        actor: .p1,
        type: 'abilityTriggered',
        kind: 'ability',
        message: 'Ability fired.',
      ),
      GameLogEntry(
        sequence: 7,
        turnNumber: 2,
        actor: .p1,
        type: 'searchResolved',
        kind: 'search',
        message: 'Searched deck.',
      ),
      GameLogEntry(
        sequence: 8,
        turnNumber: 3,
        actor: .p2,
        type: 'matchEnded',
        kind: 'matchLifecycle',
        message: 'Beta wins.',
      ),
    ];

    await pumpLog(tester, entries: entries, size: const Size(480, 1200));

    final colors = RealmStyle.of(
      tester.element(_key('corsair_action_log_sheet')),
    ).colors;

    Color iconBg(int sequence) {
      final box = tester.widget<DecoratedBox>(
        _key('corsair_log_icon_$sequence'),
      );
      return (box.decoration as BoxDecoration).color!;
    }

    expect(find.text('Mulligan · Alpha · #1'), findsOneWidget);
    expect(find.text('Result · Beta · #8'), findsOneWidget);
    expect(iconBg(1), colors.sunken);
    expect(iconBg(2), colors.leafSoft);
    expect(iconBg(3), colors.emberSoft);
    expect(iconBg(4), colors.dangerSoft);
    expect(iconBg(5), colors.dangerSoft);
    expect(iconBg(6), colors.brandSoft);
    expect(iconBg(7), colors.brandSoft);
    expect(iconBg(8), colors.brand);

    expect(
      tester.widget<Text>(_key('corsair_log_turn_count_0')).data,
      '1 event',
    );
    expect(
      tester.widget<Text>(_key('corsair_log_turn_count_1')).data,
      '2 events',
    );
    expect(
      tester.widget<Text>(_key('corsair_log_turn_count_2')).data,
      '4 events',
    );
    expect(
      tester.widget<Text>(_key('corsair_log_turn_count_3')).data,
      '1 event',
    );
  });

  test('formatActionLogText handles empty and multi-turn transcripts', () {
    expect(
      formatActionLogText(
        entries: const [],
        p1Handle: 'Alpha',
        p2Handle: 'Beta',
        words: const GameWords(),
      ),
      isEmpty,
    );

    final text = formatActionLogText(
      entries: const [
        GameLogEntry(
          sequence: 1,
          turnNumber: 0,
          actor: null,
          type: 'matchStarted',
          kind: 'matchLifecycle',
          message: 'Match started.',
        ),
        GameLogEntry(
          sequence: 2,
          turnNumber: 1,
          actor: .p1,
          type: 'cardPlayed',
          kind: 'play',
          message: 'Alpha played Harbor Scout.',
        ),
        GameLogEntry(
          sequence: 3,
          turnNumber: 1,
          actor: .p2,
          type: 'matchEnded',
          kind: 'matchLifecycle',
          message: 'Beta won.',
        ),
      ],
      p1Handle: 'Alpha',
      p2Handle: 'Beta',
      words: const GameWords(),
    );

    expect(
      text,
      '=== Setup ===\n'
      '[#1] Match (Match): Match started.\n'
      '\n'
      '=== Turn 1 ===\n'
      '[#2] Play (Alpha): Alpha played Harbor Scout.\n'
      '[#3] Result (Beta): Beta won.',
    );
  });

  testWidgets('copies filtered transcript and resets feedback timer', (
    tester,
  ) async {
    String? copiedText;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<Object?, Object?>;
              copiedText = args['text'] as String?;
            }
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await pumpLog(tester, entries: sampleEntries);

    await tester.tap(_key('corsair_log_filter_mine'));
    await tester.pumpAndSettle();

    final copyFinder = _key('corsair_log_copy_button');
    expect(
      tester.widget<RealmIconButton>(copyFinder).tooltip,
      'Copy action log',
    );

    await tester.tap(copyFinder);
    await tester.pump();

    expect(
      copiedText,
      '=== Setup ===\n'
      '[#1] Match (Alpha): Alpha won the roll.\n'
      '\n'
      '=== Turn 1 ===\n'
      '[#2] Play (Alpha): Alpha played Harbor Scout.',
    );
    expect(
      tester.widget<RealmIconButton>(copyFinder).tooltip,
      'Copied action log',
    );

    await tester.pump(const Duration(seconds: 2));
    expect(
      tester.widget<RealmIconButton>(copyFinder).tooltip,
      'Copy action log',
    );
  });

  testWidgets('disables copy button when log is empty', (tester) async {
    await pumpLog(tester, entries: const []);

    final copyButton = tester.widget<RealmIconButton>(
      _key('corsair_log_copy_button'),
    );
    expect(copyButton.onPressed, isNull);
    expect(find.text('No events recorded yet.'), findsOneWidget);
  });

  testWidgets('shows jump-to-latest button when scrolled up and scrolls back', (
    tester,
  ) async {
    final many = [
      for (var i = 0; i < 30; i++)
        GameLogEntry(
          sequence: i + 1,
          turnNumber: (i ~/ 3) + 1,
          actor: i.isEven ? .p1 : .p2,
          type: 'playCard',
          message: 'Event number ${i + 1}',
        ),
    ];

    await pumpLog(tester, entries: many, size: const Size(390, 500));
    expect(_key('corsair_log_jump_latest'), findsNothing);

    await tester.drag(_key('corsair_action_log_list'), const Offset(0, 1500));
    await tester.pumpAndSettle();
    expect(_key('corsair_log_jump_latest'), findsOneWidget);

    await tester.tap(_key('corsair_log_jump_latest'));
    await tester.pumpAndSettle();
    expect(find.text('Event number 30'), findsOneWidget);
    expect(_key('corsair_log_jump_latest'), findsNothing);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets(
      'meets accessibility guidelines in ${brightness.name} seed=0x${seed.toRadixString(16)} at $size',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await pumpLog(
            tester,
            entries: sampleEntries,
            onClose: () {},
            brightness: brightness,
            seed: seed,
            size: size,
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          expect(tester.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
    );
  }
}

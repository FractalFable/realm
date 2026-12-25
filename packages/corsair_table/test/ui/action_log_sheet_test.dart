import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: ActionLogSheet(
            entries: entries,
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
            viewerSeat: viewerSeat,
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
}

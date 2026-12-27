import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

CardCatalog _syntheticCatalog() => CardCatalog.fromManifest(
  CardPackManifest(
    packId: 'stats-panel-test',
    name: 'Stats Panel Test',
    version: '1.0.0',
    cards: [
      CardDefinition(
        id: 'ST-L1',
        name: 'Fleet Captain',
        type: .leader,
        colors: const {.red, .blue},
        power: 5000,
        life: 4,
      ),
      CardDefinition(
        id: 'ST-01',
        name: 'Dual Vanguard',
        type: .character,
        colors: const {.red, .blue},
        cost: 3,
        power: 4000,
        counter: 1000,
        keywords: const {.rush, .evasive},
        traits: const [' Vanguard ', 'Vanguard', 'Sky', ''],
        triggerText: '[Trigger] Draw 1.',
      ),
      CardDefinition(
        id: 'ST-02',
        name: 'Heavy Shielder',
        type: .character,
        colors: const {.blue},
        cost: 4,
        power: 6000,
        counter: 2000,
        keywords: const {.blocker, .rush},
        traits: const ['Shield', 'Harbor'],
      ),
      CardDefinition(
        id: 'ST-03',
        name: 'Tide Surge',
        type: .event,
        colors: const {.blue},
        cost: 2,
        abilities: const [
          CardAbility(
            id: 'life_draw',
            trigger: .lifeTrigger,
            effects: [DrawCardsEffect(1)],
          ),
        ],
        traits: const ['Tactic', 'alpha'],
      ),
      CardDefinition(
        id: 'ST-04',
        name: 'Beacon Pier',
        type: .stage,
        colors: const {.red},
        cost: 1,
        traits: const ['Outpost', 'Beta', 'Coastal'],
      ),
    ],
  ),
);

void main() {
  final syntheticCatalog = _syntheticCatalog();

  Future<void> pumpPanel(
    WidgetTester tester, {
    required DeckStats stats,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    Size size = const Size(1280, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: VenueBranding(name: 'Example Arena', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: DeckStatsPanel(stats: stats),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  RealmTag tagContainingKey(WidgetTester tester, Key key) =>
      tester.widget<RealmTag>(
        find.ancestor(of: find.byKey(key), matching: find.byType(RealmTag)),
      );

  group('computeDeckStats and DeckStats', () {
    test(
      'computes averages, counter ratios, keywords, and deduplicated traits',
      () {
        final stats = computeDeckStats(const [
          DeckEntry(cardId: 'ST-01', count: 3),
          DeckEntry(cardId: 'ST-02', count: 2),
          DeckEntry(cardId: 'ST-03', count: 1),
          DeckEntry(cardId: 'ST-04', count: 1),
        ], syntheticCatalog);

        expect(stats.totalCards, 7);
        expect(stats.colorCounts, {CardColor.red: 4, CardColor.blue: 6});
        expect(stats.typeCounts, {
          CardType.character: 5,
          CardType.event: 1,
          CardType.stage: 1,
        });
        expect(stats.counterCounts, {0: 2, 1000: 3, 2000: 2});
        expect(stats.triggerCount, 4);
        // (3*3 + 2*4 + 1*2 + 1*1) / 7 = 20 / 7
        expect(stats.averageCost, closeTo(20 / 7, 0.0001));
        // Only Characters count toward average power: (3*4000 + 2*6000) / 5
        expect(stats.averageCharacterPower, 4800);
        expect(stats.totalCounterValue, 7000);
        expect(stats.counterableCount, 5);
        expect(stats.nonCounterCount, 2);
        expect(stats.counterableRatio, closeTo(5 / 7, 0.0001));
        expect(stats.nonCounterRatio, closeTo(2 / 7, 0.0001));
        expect(stats.hasHighNonCounterShare, isFalse);
        expect(stats.keywordCounts, {
          CardKeyword.rush: 5,
          CardKeyword.evasive: 3,
          CardKeyword.blocker: 2,
        });
        expect(stats.traitCounts, {
          'Vanguard': 3,
          'Sky': 3,
          'Shield': 2,
          'Harbor': 2,
          'Tactic': 1,
          'alpha': 1,
          'Outpost': 1,
          'Beta': 1,
          'Coastal': 1,
        });

        final top = stats.topTraits();
        expect(top.map((e) => '${e.key}:${e.value}').toList(), [
          'Sky:3',
          'Vanguard:3',
          'Harbor:2',
          'Shield:2',
          'alpha:1',
          'Beta:1',
        ]);
        expect(stats.topTraits(limit: 0), isEmpty);
      },
    );

    test('flags high non-counter share starting at exactly 40%', () {
      final belowThreshold = DeckStats(
        colorCounts: const {.blue: 10},
        typeCounts: const {.character: 10},
        counterCounts: const {0: 3, 1000: 7},
        triggerCount: 0,
        totalCards: 10,
      );
      expect(belowThreshold.counterableCount, 7);
      expect(belowThreshold.nonCounterCount, 3);
      expect(belowThreshold.hasHighNonCounterShare, isFalse);

      final atThreshold = DeckStats(
        colorCounts: const {.blue: 10},
        typeCounts: const {.character: 10},
        counterCounts: const {0: 4, 1000: 6},
        triggerCount: 0,
        totalCards: 10,
      );
      expect(atThreshold.counterableCount, 6);
      expect(atThreshold.nonCounterCount, 4);
      expect(atThreshold.hasHighNonCounterShare, isTrue);
    });

    test('handles empty, non-positive, and unknown entries safely', () {
      final stats = computeDeckStats(const [
        DeckEntry(cardId: 'ST-01', count: 0),
        DeckEntry(cardId: 'UNKNOWN-999', count: 4),
      ], syntheticCatalog);

      expect(stats.totalCards, 0);
      expect(stats.averageCost, 0);
      expect(stats.averageCharacterPower, 0);
      expect(stats.totalCounterValue, 0);
      expect(stats.counterableCount, 0);
      expect(stats.nonCounterCount, 0);
      expect(stats.counterableRatio, 0);
      expect(stats.nonCounterRatio, 0);
      expect(stats.hasHighNonCounterShare, isFalse);
      expect(stats.keywordCounts, isEmpty);
      expect(stats.traitCounts, isEmpty);
    });

    test('computes built-in EX02 starter deck stats', () {
      final catalog = buildDefaultCorsairCatalog();
      final deck = buildEx02StarterDeck();
      final stats = computeDeckStats(deck.mainDeck, catalog);

      expect(stats.totalCards, 50);
      expect(stats.averageCost, greaterThan(0));
      expect(stats.averageCharacterPower, greaterThan(0));
      expect(stats.keywordCounts, isNotEmpty);
      expect(stats.traitCounts, isNotEmpty);
      expect(stats.counterableCount + stats.nonCounterCount, 50);
    });
  });

  group('DeckStatsPanel', () {
    testWidgets('renders empty state and hides populated sections', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        stats: computeDeckStats(const [], syntheticCatalog),
      );

      expect(find.text('Deck Stats'), findsOneWidget);
      expect(find.text('Triggers: 0'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_decks_stats_empty')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_stat_avg_cost')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_stat_avg_power')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_stat_type_bar')),
        findsNothing,
      );
      expect(find.text('Keywords'), findsNothing);
      expect(find.text('Top Traits'), findsNothing);
    });

    testWidgets(
      'renders headline tags, bar, colors, counters, keywords, and top traits',
      (tester) async {
        final stats = computeDeckStats(const [
          DeckEntry(cardId: 'ST-01', count: 3),
          DeckEntry(cardId: 'ST-02', count: 2),
          DeckEntry(cardId: 'ST-03', count: 1),
          DeckEntry(cardId: 'ST-04', count: 1),
        ], syntheticCatalog);
        await pumpPanel(tester, stats: stats);

        expect(find.textContaining('Triggers:'), findsOneWidget);
        expect(find.text('Triggers: 4'), findsOneWidget);
        expect(find.text('Avg Cost 2.9'), findsOneWidget);
        expect(find.text('Avg Power 4800'), findsOneWidget);
        expect(find.text('With Counter 71% (+7000)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('corsair_decks_stat_type_bar')),
          findsOneWidget,
        );
        expect(find.text('Character: 5'), findsOneWidget);
        expect(find.text('Event: 1'), findsOneWidget);
        expect(find.text('Stage: 1'), findsOneWidget);
        expect(find.text('Red 4'), findsOneWidget);
        expect(find.text('Blue 6'), findsOneWidget);
        expect(find.text('No Counter: 2'), findsOneWidget);
        expect(find.text('+1000 Counter: 3'), findsOneWidget);
        expect(find.text('+2000 Counter: 2'), findsOneWidget);
        expect(find.text('Rush: 5'), findsOneWidget);
        expect(find.text('Evasive: 3'), findsOneWidget);
        expect(find.text('Blocker: 2'), findsOneWidget);
        expect(find.text('Sky: 3'), findsOneWidget);
        expect(find.text('Vanguard: 3'), findsOneWidget);
        expect(find.text('Harbor: 2'), findsOneWidget);
        expect(find.text('Shield: 2'), findsOneWidget);
        expect(find.text('alpha: 1'), findsOneWidget);
        expect(find.text('Beta: 1'), findsOneWidget);
        expect(find.text('+3 more'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('corsair_decks_stat_trait_Coastal')),
          findsNothing,
        );

        // Counter tones stay calm below 40% non-counter, good for +2000.
        expect(
          tester
              .widget<RealmTag>(
                find.byKey(
                  const ValueKey('corsair_decks_stat_counter_summary'),
                ),
              )
              .tone,
          RealmTone.calm,
        );
        expect(
          tagContainingKey(
            tester,
            const ValueKey('corsair_decks_stat_counter_0'),
          ).tone,
          RealmTone.calm,
        );
        expect(
          tagContainingKey(
            tester,
            const ValueKey('corsair_decks_stat_counter_2000'),
          ).tone,
          RealmTone.good,
        );
      },
    );

    testWidgets('uses attention tone when non-counter share is at least 40%', (
      tester,
    ) async {
      final stats = DeckStats(
        colorCounts: const {.blue: 10},
        typeCounts: const {.character: 6, .event: 4},
        counterCounts: const {0: 4, 1000: 4, 2000: 2},
        triggerCount: 0,
        totalCards: 10,
        averageCost: 3,
        averageCharacterPower: 4500,
        totalCounterValue: 8000,
      );
      await pumpPanel(tester, stats: stats);

      expect(
        tester
            .widget<RealmTag>(
              find.byKey(const ValueKey('corsair_decks_stat_counter_summary')),
            )
            .tone,
        RealmTone.attention,
      );
      expect(
        tagContainingKey(
          tester,
          const ValueKey('corsair_decks_stat_counter_0'),
        ).tone,
        RealmTone.attention,
      );
      expect(
        tagContainingKey(
          tester,
          const ValueKey('corsair_decks_stat_counter_2000'),
        ).tone,
        RealmTone.good,
      );
      expect(
        tester
            .widget<RealmTag>(
              find.byKey(const ValueKey('corsair_decks_trigger_count')),
            )
            .tone,
        RealmTone.calm,
      );
    });

    testWidgets('hides composition bar when main-deck type counts are zero', (
      tester,
    ) async {
      final stats = DeckStats(
        colorCounts: const {.red: 1},
        typeCounts: const {.leader: 1},
        counterCounts: const {0: 1},
        triggerCount: 0,
        totalCards: 1,
      );
      await pumpPanel(tester, stats: stats);

      expect(
        find.byKey(const ValueKey('corsair_decks_stat_type_bar')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_stat_avg_power')),
        findsNothing,
      );
    });

    for (final (brightness, seed, size, label) in [
      (Brightness.light, 0xFF1565C0, const Size(390, 844), 'light 390 blue'),
      (Brightness.dark, 0xFF1565C0, const Size(1280, 800), 'dark 1280 blue'),
      (Brightness.light, 0xFF00695C, const Size(1280, 800), 'light 1280 teal'),
      (Brightness.dark, 0xFF00695C, const Size(390, 844), 'dark 390 teal'),
    ]) {
      testWidgets('meets layout and accessibility ($label)', (tester) async {
        final semantics = tester.ensureSemantics();
        final stats = computeDeckStats(
          buildEx02StarterDeck().mainDeck,
          buildDefaultCorsairCatalog(),
        );
        await pumpPanel(
          tester,
          stats: stats,
          brightness: brightness,
          seed: seed,
          size: size,
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        semantics.dispose();
      });
    }
  });
}

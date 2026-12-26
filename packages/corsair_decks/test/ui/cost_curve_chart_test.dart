import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  Future<void> pumpChart(
    WidgetTester tester, {
    required Map<int, int> costCounts,
    required int totalCards,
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
            child: DeckCostCurveChart(
              costCounts: costCounts,
              totalCards: totalCards,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('costCurveBandForBucket', () {
    test('maps cost buckets into early, mid, and late bands', () {
      expect(costCurveBandForBucket(-2), CostCurveBand.early);
      expect(costCurveBandForBucket(0), CostCurveBand.early);
      expect(costCurveBandForBucket(1), CostCurveBand.early);
      expect(costCurveBandForBucket(2), CostCurveBand.early);
      expect(costCurveBandForBucket(3), CostCurveBand.mid);
      expect(costCurveBandForBucket(4), CostCurveBand.mid);
      expect(costCurveBandForBucket(5), CostCurveBand.late);
      expect(costCurveBandForBucket(6), CostCurveBand.late);
      expect(costCurveBandForBucket(7), CostCurveBand.late);
      expect(costCurveBandForBucket(12), CostCurveBand.late);
    });
  });

  group('computeCostCurveSummary', () {
    test('returns empty summary for empty map', () {
      final summary = computeCostCurveSummary(const {});

      expect(summary.buckets, List<int>.filled(8, 0));
      expect(summary.totalCards, 0);
      expect(summary.isEmpty, isTrue);
      expect(summary.peakCount, 0);
      expect(summary.peakBuckets, isEmpty);
      expect(summary.peakLabel, isEmpty);
      expect(summary.earlyCount, 0);
      expect(summary.midCount, 0);
      expect(summary.lateCount, 0);
      expect(summary.earlyShare, 0);
      expect(summary.midShare, 0);
      expect(summary.lateShare, 0);
      expect(summary.profile, CostCurveProfile.empty);
    });

    test('ignores non-positive counts and folds out-of-range keys', () {
      final summary = computeCostCurveSummary(const {
        -3: 2,
        0: 1,
        1: 0,
        2: -4,
        3: 5,
        7: 3,
        9: 4,
      });

      expect(summary.buckets, const [3, 0, 0, 5, 0, 0, 0, 7]);
      expect(summary.totalCards, 15);
      expect(summary.isEmpty, isFalse);
      expect(summary.peakCount, 7);
      expect(summary.peakBuckets, const [7]);
      expect(summary.peakLabel, 'Peak 7+ (7)');
      expect(summary.earlyCount, 3);
      expect(summary.midCount, 5);
      expect(summary.lateCount, 7);
      expect(summary.earlyShare, closeTo(3 / 15, 0.0001));
      expect(summary.midShare, closeTo(5 / 15, 0.0001));
      expect(summary.lateShare, closeTo(7 / 15, 0.0001));
    });

    test('reports tied peaks in sorted bucket order', () {
      final summary = computeCostCurveSummary(const {2: 10, 3: 6, 4: 10, 6: 4});

      expect(summary.peakCount, 10);
      expect(summary.peakBuckets, const [2, 4]);
      expect(summary.peakLabel, 'Peak 2/4 (10)');
    });

    test('classifies low, balanced, and high curve profiles', () {
      final low = computeCostCurveSummary(const {1: 10, 2: 15, 3: 15, 5: 10});
      expect(low.earlyShare, closeTo(0.50, 0.0001));
      expect(low.lateShare, closeTo(0.20, 0.0001));
      expect(low.profile, CostCurveProfile.low);

      final balanced = computeCostCurveSummary(const {
        1: 8,
        2: 10,
        3: 12,
        4: 10,
        5: 6,
        6: 4,
      });
      expect(balanced.earlyShare, closeTo(0.36, 0.0001));
      expect(balanced.lateShare, closeTo(0.20, 0.0001));
      expect(balanced.profile, CostCurveProfile.balanced);

      final high = computeCostCurveSummary(const {2: 10, 4: 22, 5: 10, 7: 8});
      expect(high.lateShare, closeTo(0.36, 0.0001));
      expect(high.profile, CostCurveProfile.high);

      final polarized = computeCostCurveSummary(const {1: 12, 6: 8});
      expect(polarized.earlyShare, closeTo(0.60, 0.0001));
      expect(polarized.lateShare, closeTo(0.40, 0.0001));
      expect(polarized.profile, CostCurveProfile.high);
    });
  });

  group('DeckCostCurveChart', () {
    testWidgets('renders empty state cleanly', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpChart(tester, costCounts: const {}, totalCards: 0);

      expect(find.text('Cost Curve'), findsOneWidget);
      expect(find.text('0 cards'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_decks_cost_curve_empty')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_cost_curve_profile')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_cost_curve_peak')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_cost_curve_tempo_bar')),
        findsNothing,
      );
      expect(find.bySemanticsLabel(RegExp('Cost curve empty')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('renders balanced curve, all buckets, and tempo mix', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpChart(
        tester,
        costCounts: const {0: 2, 1: 6, 2: 10, 3: 12, 4: 10, 5: 6, 6: 2, 7: 2},
        totalCards: 50,
      );

      final profileTag = tester.widget<RealmTag>(
        find.byKey(const ValueKey('corsair_decks_cost_curve_profile')),
      );
      expect(profileTag.tone, RealmTone.brand);
      expect(find.text('Balanced'), findsOneWidget);
      expect(find.text('50 cards'), findsOneWidget);
      expect(find.text('Peak 3 (12)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_decks_cost_curve_tempo_bar')),
        findsOneWidget,
      );

      for (var cost = 0; cost <= 7; cost++) {
        expect(
          find.byKey(ValueKey('corsair_decks_cost_count_$cost')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey('corsair_decks_cost_bar_$cost')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey('corsair_decks_cost_label_$cost')),
          findsOneWidget,
        );
      }
      expect(find.text('7+'), findsOneWidget);
      expect(find.text('Early 36%'), findsOneWidget);
      expect(find.text('Mid 44%'), findsOneWidget);
      expect(find.text('Late 20%'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Cost curve for 50 cards: cost 0: 2, cost 1: 6, cost 2: 10, '
          'cost 3: 12, cost 4: 10, cost 5: 6, cost 6: 2, cost 7+: 2. '
          'Peak 3 (12). '
          'Early 0–2: 18 (36%), Mid 3–4: 22 (44%), Late 5+: 10 (20%).',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('shows Low Curve and High Curve profile tones', (tester) async {
      await pumpChart(
        tester,
        costCounts: const {1: 12, 2: 16, 3: 14, 5: 8},
        totalCards: 50,
      );
      expect(
        tester
            .widget<RealmTag>(
              find.byKey(const ValueKey('corsair_decks_cost_curve_profile')),
            )
            .tone,
        RealmTone.good,
      );
      expect(find.text('Low Curve'), findsOneWidget);

      await pumpChart(
        tester,
        costCounts: const {2: 10, 4: 18, 5: 12, 7: 10},
        totalCards: 50,
      );
      expect(
        tester
            .widget<RealmTag>(
              find.byKey(const ValueKey('corsair_decks_cost_curve_profile')),
            )
            .tone,
        RealmTone.attention,
      );
      expect(find.text('High Curve'), findsOneWidget);
    });

    testWidgets('highlights tied peak bucket labels', (tester) async {
      await pumpChart(
        tester,
        costCounts: const {2: 10, 3: 6, 4: 10, 6: 4},
        totalCards: 30,
      );

      expect(find.text('Peak 2/4 (10)'), findsOneWidget);

      final peakTwo = tester.widget<Text>(
        find.byKey(const ValueKey('corsair_decks_cost_label_2')),
      );
      final nonPeakThree = tester.widget<Text>(
        find.byKey(const ValueKey('corsair_decks_cost_label_3')),
      );
      final peakFour = tester.widget<Text>(
        find.byKey(const ValueKey('corsair_decks_cost_label_4')),
      );
      expect(peakTwo.style?.fontWeight, FontWeight.w700);
      expect(peakFour.style?.fontWeight, FontWeight.w700);
      expect(nonPeakThree.style?.fontWeight, isNot(FontWeight.w700));
    });

    testWidgets(
      'formats singular card and falls back when totalCards is zero',
      (tester) async {
        await pumpChart(tester, costCounts: const {2: 1}, totalCards: 0);
        expect(find.text('1 card'), findsOneWidget);
        expect(find.text('Peak 2 (1)'), findsOneWidget);

        await pumpChart(tester, costCounts: const {1: 2, 4: 3}, totalCards: 0);
        expect(find.text('5 cards'), findsOneWidget);
        expect(find.text('Peak 4 (3)'), findsOneWidget);
      },
    );

    for (final (brightness, seed, size, label) in [
      (Brightness.light, 0xFF1565C0, const Size(390, 844), 'light 390 blue'),
      (Brightness.dark, 0xFF1565C0, const Size(1280, 800), 'dark 1280 blue'),
      (Brightness.light, 0xFF00695C, const Size(1280, 800), 'light 1280 teal'),
      (Brightness.dark, 0xFF00695C, const Size(390, 844), 'dark 390 teal'),
    ]) {
      testWidgets('meets layout and accessibility ($label)', (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpChart(
          tester,
          costCounts: const {0: 2, 1: 6, 2: 10, 3: 12, 4: 10, 5: 6, 6: 2, 7: 2},
          totalCards: 50,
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

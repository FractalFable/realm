import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final ex02Deck = buildEx02StarterDeck();

  Future<void> pumpDialog(
    WidgetTester tester, {
    required List<DeckEntry> entries,
    String deckName = 'Tidebreak Wayfarers',
    int initialSeed = 1337,
    Brightness brightness = .light,
    int seed = 0xFF00695C,
    Size size = const Size(1280, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          VenueBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                key: const ValueKey('open_sim'),
                onPressed: () => showOpeningHandDialog(
                  context,
                  catalog: catalog,
                  entries: entries,
                  deckName: deckName,
                  initialSeed: initialSeed,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_sim')));
    await tester.pumpAndSettle();
  }

  group('Opening hand pure helpers', () {
    test('shuffles deterministically and computes accurate stats', () {
      final expanded = expandMainDeckEntries(ex02Deck.mainDeck);
      expect(expanded, hasLength(50));
      final first = shuffleDeckWithSeed(expanded, 42);
      final second = shuffleDeckWithSeed(expanded, 42);
      expect(first, equals(second));

      final drawn = first.take(5).toList();
      final stats = computeOpeningHandStats(drawn, catalog);
      expect(stats.cardCount, 5);
      final expectedP1 = drawn
          .where((id) => (catalog[id]?.cost ?? 99) <= 1)
          .length;
      final expectedP2 = drawn
          .where((id) => (catalog[id]?.cost ?? 99) <= 2)
          .length;
      final expectedCounter = drawn.fold<int>(
        0,
        (sum, id) => sum + (catalog[id]?.counter ?? 0),
      );
      expect(stats.playableAt1, expectedP1);
      expect(stats.playableAt2, expectedP2);
      expect(stats.totalCounter, expectedCounter);

      // Unknown card IDs contribute safely without throwing.
      final unknownStats = computeOpeningHandStats(const [
        'MISSING-999',
      ], catalog);
      expect(unknownStats.playableAt1, 0);
      expect(unknownStats.averageCost, 0);
      expect(unknownStats.totalCounter, 0);
    });
  });

  group('OpeningHandDialog interactions', () {
    testWidgets('supports Draw Card, Mulligan, New Seed, and Close', (
      tester,
    ) async {
      await pumpDialog(tester, entries: ex02Deck.mainDeck, initialSeed: 777);

      expect(find.text('Opening Hand Simulator'), findsOneWidget);
      expect(find.textContaining('Drawn: 5/50'), findsOneWidget);
      expect(find.textContaining('Seed: 777'), findsOneWidget);
      expect(find.textContaining('Mulligans: 0'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_hand_draw_button')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Drawn: 6/50'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_decks_hand_card_5')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_hand_mulligan_button')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Drawn: 5/50'), findsOneWidget);
      expect(find.textContaining('Mulligans: 1'), findsOneWidget);
      expect(find.textContaining('Seed: 777'), findsNothing);

      final seedAfterMulligan = tester
          .widget<Text>(find.byKey(const ValueKey('corsair_decks_hand_meta')))
          .data;
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_hand_new_seed_button')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Mulligans: 0'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('corsair_decks_hand_meta')))
            .data,
        isNot(equals(seedAfterMulligan)),
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_hand_close_button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Opening Hand Simulator'), findsNothing);
    });

    testWidgets('handles empty deck and small decks (< 5 cards)', (
      tester,
    ) async {
      await pumpDialog(tester, entries: const []);
      expect(
        find.byKey(const ValueKey('corsair_decks_hand_empty')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('corsair_decks_hand_mulligan_button')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('corsair_decks_hand_draw_button')),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_hand_close_button')),
      );
      await tester.pumpAndSettle();

      await pumpDialog(
        tester,
        entries: const [DeckEntry(cardId: 'EX02-003', count: 2)],
      );
      expect(find.textContaining('Drawn: 2/2'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('corsair_decks_hand_draw_button')),
            )
            .onPressed,
        isNull,
      );
    });
  });

  for (final (label, brightness, seed, size) in [
    ('light_teal_compact', Brightness.light, 0xFF00695C, const Size(390, 844)),
    ('dark_amber_expanded', Brightness.dark, 0xFFE65100, const Size(1280, 800)),
  ]) {
    testWidgets('meets accessibility guidelines ($label)', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpDialog(
        tester,
        entries: ex02Deck.mainDeck,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}

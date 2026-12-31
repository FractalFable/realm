import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// What a card does, in the look of a printed one.
Finder _cardText(String text) => find.byWidgetPredicate(
  (widget) => switch (widget) {
    EffectText(text: final shown) ||
    TriggerText(text: final shown) => shown == text,
    _ => false,
  },
);

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final ex02Deck = buildEx02StarterDeck();

  Future<void> pumpDialog(
    WidgetTester tester, {
    required List<DeckEntry> entries,
    CardCatalog? customCatalog,
    String deckName = 'Tidebreak Wayfarers',
    int initialSeed = 1337,
    Brightness brightness = .light,
    int seed = 0xFF00695C,
    Size size = const Size(1280, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: VenueBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => Center(
              child: RealmButton(
                key: const ValueKey('open_sim'),
                onPressed: () => showOpeningHandDialog(
                  context,
                  catalog: customCatalog ?? catalog,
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
      final expectedTriggers = drawn
          .where((id) => (catalog[id]?.triggerText.trim() ?? '').isNotEmpty)
          .length;
      final expectedNonCounters = drawn
          .where((id) => catalog[id] != null && catalog[id]!.counter == 0)
          .length;
      expect(stats.playableAt1, expectedP1);
      expect(stats.playableAt2, expectedP2);
      expect(stats.totalCounter, expectedCounter);
      expect(stats.triggerCount, expectedTriggers);
      expect(stats.nonCounterCount, expectedNonCounters);

      // Unknown card IDs contribute safely without throwing.
      final unknownStats = computeOpeningHandStats(const [
        'MISSING-999',
      ], catalog);
      expect(unknownStats.playableAt1, 0);
      expect(unknownStats.averageCost, 0);
      expect(unknownStats.totalCounter, 0);
      expect(unknownStats.triggerCount, 0);
      expect(unknownStats.nonCounterCount, 0);
    });
  });

  group('OpeningHandDialog interactions', () {
    testWidgets('deals the hand of the rules', (tester) async {
      final lanterns = buildDefaultCorsairCatalog(customPack: lanternPack());
      await pumpDialog(
        tester,
        customCatalog: lanterns,
        entries: lanterns.starterDecks.first.deck.mainDeck,
      );
      expect(find.textContaining('Drawn: 4/20'), findsOneWidget);
      // This game has no second opening hand.
      expect(
        find.byKey(const ValueKey('corsair_decks_hand_mulligan_button')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_hand_draw_button')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Draw #1'), findsOneWidget);
    });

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
      expect(find.textContaining('Draw #1'), findsOneWidget);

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

    testWidgets('uses catalog manifest resourceLabel in playability tags', (
      tester,
    ) async {
      final customCatalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'custom-test',
          name: 'Custom Test Pack',
          version: '1.0.0',
          resourceLabel: 'Aether',
          cards: catalog.manifest.cards,
        ),
      );
      await pumpDialog(
        tester,
        entries: ex02Deck.mainDeck,
        customCatalog: customCatalog,
        initialSeed: 777,
      );

      expect(find.textContaining('1 Aether:'), findsOneWidget);
      expect(find.textContaining('2 Aether:'), findsOneWidget);
      expect(find.textContaining('1 Energy:'), findsNothing);
      expect(find.textContaining('2 Energy:'), findsNothing);
    });

    testWidgets(
      'renders tile details, trigger/no-counter stats, and omits +0 counter',
      (tester) async {
        final triggerCard = catalog.manifest.cards.firstWhere(
          (c) => c.triggerText.trim().isNotEmpty,
        );
        final noCounterCard = catalog.manifest.cards.firstWhere(
          (c) => c.counter == 0 && c.type != .leader,
        );
        final keywordCard = catalog.manifest.cards.firstWhere(
          (c) => c.keywords.isNotEmpty && c.type != .leader,
        );
        final entries = [
          DeckEntry(cardId: triggerCard.id, count: 1),
          DeckEntry(cardId: noCounterCard.id, count: 1),
          DeckEntry(cardId: keywordCard.id, count: 1),
          const DeckEntry(cardId: 'EX02-003', count: 3),
        ];
        final drawn = shuffleDeckWithSeed(
          expandMainDeckEntries(entries),
          777,
        ).take(5).toList();
        final expectedStats = computeOpeningHandStats(drawn, catalog);

        await pumpDialog(tester, entries: entries, initialSeed: 777);

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('corsair_decks_hand_stat_triggers')),
            matching: find.text('Triggers: ${expectedStats.triggerCount}'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(
              const ValueKey('corsair_decks_hand_stat_no_counter'),
            ),
            matching: find.text('No Counter: ${expectedStats.nonCounterCount}'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('+0'), findsNothing);

        final firstCard = catalog[drawn.first]!;
        expect(
          find.textContaining(catalog.words.cardType(firstCard.type)),
          findsWidgets,
        );
        if (firstCard.power case final power?) {
          expect(find.textContaining('$power'), findsWidgets);
        }
        if (drawn.contains(triggerCard.id)) {
          expect(find.textContaining('Trigger'), findsWidgets);
        }
        if (drawn.contains(keywordCard.id)) {
          expect(
            find.textContaining(
              catalog.words.keyword(keywordCard.keywords.first),
            ),
            findsWidgets,
          );
        }

        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_draw_button')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Draw #1'), findsOneWidget);
      },
    );

    testWidgets(
      'supports inline card inspection, toggle, close, and mulligan reset',
      (tester) async {
        final shuffled = shuffleDeckWithSeed(
          expandMainDeckEntries(ex02Deck.mainDeck),
          777,
        );
        final firstCard = catalog[shuffled.first]!;

        await pumpDialog(tester, entries: ex02Deck.mainDeck, initialSeed: 777);
        expect(
          find.byKey(const ValueKey('corsair_decks_hand_selected_detail')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_card_0')),
        );
        await tester.pumpAndSettle();
        final detail = find.byKey(
          const ValueKey('corsair_decks_hand_selected_detail'),
        );
        expect(detail, findsOneWidget);
        expect(
          find.descendant(of: detail, matching: find.text(firstCard.name)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: detail,
            matching: find.textContaining(
              catalog.words.cardType(firstCard.type),
            ),
          ),
          findsOneWidget,
        );
        if (firstCard.effectText.trim().isNotEmpty) {
          expect(
            find.descendant(
              of: detail,
              matching: _cardText(firstCard.effectText.trim()),
            ),
            findsOneWidget,
          );
        }
        if (firstCard.triggerText.trim().isNotEmpty) {
          expect(
            find.descendant(
              of: detail,
              matching: _cardText(firstCard.triggerText.trim()),
            ),
            findsOneWidget,
          );
        }

        // Close button hides detail panel.
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_detail_close')),
        );
        await tester.pumpAndSettle();
        expect(detail, findsNothing);

        // Tapping same card twice toggles detail panel off.
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_card_0')),
        );
        await tester.pumpAndSettle();
        expect(detail, findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_card_0')),
        );
        await tester.pumpAndSettle();
        expect(detail, findsNothing);

        // Mulligan clears active selection.
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_card_0')),
        );
        await tester.pumpAndSettle();
        expect(detail, findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_mulligan_button')),
        );
        await tester.pumpAndSettle();
        expect(detail, findsNothing);

        // Unknown card ID displays graceful fallback message.
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_close_button')),
        );
        await tester.pumpAndSettle();
        await pumpDialog(
          tester,
          entries: const [DeckEntry(cardId: 'MISSING-999', count: 1)],
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_hand_card_0')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'MISSING-999 • Card definition not found in active catalog.',
          ),
          findsOneWidget,
        );
      },
    );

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
            .widget<RealmButton>(
              find.byKey(const ValueKey('corsair_decks_hand_mulligan_button')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<RealmButton>(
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
            .widget<RealmButton>(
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
      await tester.tap(find.byKey(const ValueKey('corsair_decks_hand_card_0')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}

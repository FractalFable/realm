import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_decks/src/ui/deck_color_visuals.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  CardDefinition fullCard({
    String id = 'EX-001',
    String name = 'Harbor Vanguard',
    CardType type = .character,
    Set<CardColor> colors = const {.red},
    int? cost = 3,
    int? power = 4000,
    int counter = 1000,
    Set<CardKeyword> keywords = const {.rush, .evasive},
    List<String> traits = const [
      ' Vanguard ',
      'vanguard',
      'Harbor',
      '',
      'Sky',
      'Fleet',
      'Scout',
    ],
    String effectText = 'Draw 1 card when this Character enters play.',
    String triggerText = '[Trigger] Draw 1 card.',
    List<CardAbility> abilities = const [],
  }) => CardDefinition(
    id: id,
    name: name,
    type: type,
    colors: colors,
    cost: cost,
    power: power,
    counter: counter,
    keywords: keywords,
    traits: traits,
    effectText: effectText,
    triggerText: triggerText,
    abilities: abilities,
  );

  Future<void> pumpTile(
    WidgetTester tester, {
    required CardDefinition card,
    required int count,
    required int maxCopies,
    VoidCallback? onAdd,
    VoidCallback? onRemove,
    String keyPrefix = 'corsair_decks_pool',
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
            child: DeckCardTile(
              card: card,
              count: count,
              maxCopies: maxCopies,
              onAdd: onAdd ?? () {},
              onRemove: onRemove ?? () {},
              keyPrefix: keyPrefix,
              width: size.width - 32,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  RealmColors colorsFor({required Brightness brightness, required int seed}) =>
      RealmColors.of(Color(seed), brightness);

  BoxDecoration tileDecoration(WidgetTester tester) =>
      tester
              .widget<DecoratedBox>(
                find
                    .descendant(
                      of: find.byType(DeckCardTile),
                      matching: find.byType(DecoratedBox),
                    )
                    .first,
              )
              .decoration
          as BoxDecoration;

  group('pure helpers', () {
    test('deckCardCopyStatus classifies all copy-limit states', () {
      expect(
        deckCardCopyStatus(count: 0, maxCopies: 4),
        DeckCardCopyStatus.available,
      );
      expect(
        deckCardCopyStatus(count: 2, maxCopies: 4),
        DeckCardCopyStatus.partial,
      );
      expect(
        deckCardCopyStatus(count: 4, maxCopies: 4),
        DeckCardCopyStatus.maxed,
      );
      expect(
        deckCardCopyStatus(count: 4, maxCopies: 1),
        DeckCardCopyStatus.overLimit,
      );
      expect(
        deckCardCopyStatus(count: 0, maxCopies: 0),
        DeckCardCopyStatus.banned,
      );
      expect(
        deckCardCopyStatus(count: 2, maxCopies: 0),
        DeckCardCopyStatus.banned,
      );
      expect(
        deckCardCopyStatus(count: 1, maxCopies: -1),
        DeckCardCopyStatus.banned,
      );
    });

    test('cardHasLifeTrigger detects trigger text and lifeTrigger ability', () {
      expect(
        cardHasLifeTrigger(fullCard(triggerText: '[Trigger] Draw 1.')),
        isTrue,
      );
      expect(
        cardHasLifeTrigger(
          fullCard(
            triggerText: '',
            abilities: const [
              CardAbility(
                id: 'life_draw',
                trigger: .lifeTrigger,
                effects: [DrawCardsEffect(1)],
              ),
            ],
          ),
        ),
        isTrue,
      );
      expect(
        cardHasLifeTrigger(
          fullCard(
            triggerText: '   ',
            abilities: const [
              CardAbility(
                id: 'on_play_draw',
                trigger: .onPlay,
                effects: [DrawCardsEffect(1)],
              ),
            ],
          ),
        ),
        isFalse,
      );
    });

    test('normalizedCardTraits trims, drops blanks, and deduplicates', () {
      final card = fullCard(
        traits: const [' Harbor ', '', 'harbor', 'Sky', '  ', 'SKY', 'Fleet'],
      );
      expect(normalizedCardTraits(card), ['Harbor', 'Sky', 'Fleet']);
    });
  });

  group('DeckCardTile widget', () {
    testWidgets('renders stats, keywords, capped traits, and effect preview', (
      tester,
    ) async {
      await pumpTile(tester, card: fullCard(), count: 1, maxCopies: 4);

      expect(find.text('Harbor Vanguard'), findsOneWidget);
      expect(find.text('EX-001 • Character'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('corsair_decks_pool_cost_EX-001')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Cost 3')), findsOneWidget);
      expect(find.text('Power 4000'), findsOneWidget);
      expect(find.text('Counter +1000'), findsOneWidget);
      expect(
        tester
            .widget<RealmTag>(
              find.byKey(const ValueKey('corsair_decks_pool_counter_EX-001')),
            )
            .tone,
        RealmTone.good,
      );
      expect(find.text('Rush'), findsOneWidget);
      expect(find.text('Evasive'), findsOneWidget);
      expect(
        tester
            .widget<RealmTag>(
              find.byKey(
                const ValueKey('corsair_decks_pool_keyword_EX-001_rush'),
              ),
            )
            .tone,
        RealmTone.brand,
      );
      expect(find.text('Vanguard'), findsOneWidget);
      expect(find.text('Harbor'), findsOneWidget);
      expect(find.text('Sky'), findsOneWidget);
      expect(find.text('Fleet'), findsNothing);
      expect(find.text('+2 more'), findsOneWidget);
      expect(
        find.text('Draw 1 card when this Character enters play.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_pool_status_EX-001')),
        findsNothing,
      );
    });

    testWidgets('handles Life Trigger badge and prefix normalization', (
      tester,
    ) async {
      await pumpTile(tester, card: fullCard(), count: 0, maxCopies: 4);

      final badgeFinder = find.byKey(
        const ValueKey('corsair_decks_pool_trigger_badge_EX-001'),
      );
      expect(badgeFinder, findsOneWidget);
      expect(tester.widget<RealmTag>(badgeFinder).tone, RealmTone.attention);
      expect(find.text('[Trigger] Draw 1 card.'), findsOneWidget);
      expect(find.text('[Trigger] [Trigger] Draw 1 card.'), findsNothing);

      await pumpTile(
        tester,
        card: fullCard(id: 'EX-002', triggerText: 'Recover 1 Life.'),
        count: 0,
        maxCopies: 4,
      );
      expect(find.text('[Trigger] Recover 1 Life.'), findsOneWidget);

      await pumpTile(
        tester,
        card: fullCard(
          id: 'EX-003',
          triggerText: '',
          abilities: const [
            CardAbility(
              id: 'life_draw',
              trigger: .lifeTrigger,
              effects: [DrawCardsEffect(1)],
            ),
          ],
        ),
        count: 0,
        maxCopies: 4,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_pool_trigger_badge_EX-003')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('corsair_decks_pool_trigger_text_EX-003')),
        findsNothing,
      );
    });

    testWidgets('renders multi-band stripe for dual-color and solid for mono', (
      tester,
    ) async {
      await pumpTile(
        tester,
        card: fullCard(id: 'EX-DUAL', colors: const {.red, .blue}),
        count: 0,
        maxCopies: 4,
      );
      final dualAccent = find.byKey(
        const ValueKey('corsair_decks_pool_accent_EX-DUAL'),
      );
      expect(
        find.descendant(of: dualAccent, matching: find.byType(ClipRRect)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dualAccent, matching: find.byType(ColoredBox)),
        findsNWidgets(2),
      );
      expect(find.byType(CardColorDot), findsNWidgets(2));

      await pumpTile(
        tester,
        card: fullCard(id: 'EX-MONO', colors: const {.green}),
        count: 0,
        maxCopies: 4,
      );
      final monoAccent = find.byKey(
        const ValueKey('corsair_decks_pool_accent_EX-MONO'),
      );
      expect(
        find.descendant(of: monoAccent, matching: find.byType(ClipRRect)),
        findsNothing,
      );
      expect(find.byType(CardColorDot), findsOneWidget);
    });

    testWidgets(
      'handles available, partial, maxed, overLimit, and banned states',
      (tester) async {
        var adds = 0;
        var removes = 0;
        const seed = 0xFF1565C0;
        final lightColors = colorsFor(brightness: .light, seed: seed);

        // Available (0/4): no status tag, remove disabled, add enabled, 4 pips.
        await pumpTile(
          tester,
          card: fullCard(),
          count: 0,
          maxCopies: 4,
          onAdd: () => adds++,
          onRemove: () => removes++,
        );
        expect(
          find.byKey(const ValueKey('corsair_decks_pool_status_EX-001')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('corsair_decks_pool_pips_EX-001')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_remove_EX-001')),
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_add_EX-001')),
        );
        expect(removes, 0);
        expect(adds, 1);

        // Partial (2/4): no status tag, brand border, both callbacks fire.
        await pumpTile(
          tester,
          card: fullCard(),
          count: 2,
          maxCopies: 4,
          onAdd: () => adds++,
          onRemove: () => removes++,
        );
        expect(
          find.byKey(const ValueKey('corsair_decks_pool_status_EX-001')),
          findsNothing,
        );
        expect(
          (tileDecoration(tester).border! as Border).top.color,
          lightColors.brand,
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_remove_EX-001')),
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_add_EX-001')),
        );
        expect(removes, 1);
        expect(adds, 2);

        // Maxed (4/4): Maxed tag (good), + still active for cubit feedback.
        await pumpTile(
          tester,
          card: fullCard(),
          count: 4,
          maxCopies: 4,
          onAdd: () => adds++,
          onRemove: () => removes++,
        );
        final maxedTag = tester.widget<RealmTag>(
          find.byKey(const ValueKey('corsair_decks_pool_status_EX-001')),
        );
        expect(maxedTag.tone, RealmTone.good);
        expect(find.text('Maxed'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_add_EX-001')),
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_remove_EX-001')),
        );
        expect(adds, 3);
        expect(removes, 2);

        // Over limit (4/1): Over limit tag (bad), danger border, - enabled.
        await pumpTile(
          tester,
          card: fullCard(),
          count: 4,
          maxCopies: 1,
          onAdd: () => adds++,
          onRemove: () => removes++,
        );
        final overTag = tester.widget<RealmTag>(
          find.byKey(const ValueKey('corsair_decks_pool_status_EX-001')),
        );
        expect(overTag.tone, RealmTone.bad);
        expect(find.text('Over limit'), findsOneWidget);
        expect(
          (tileDecoration(tester).border! as Border).top.color,
          lightColors.danger,
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_remove_EX-001')),
        );
        expect(removes, 3);

        // Banned (0/0): Banned tag (bad), no pips, - disabled, + still fires.
        await pumpTile(
          tester,
          card: fullCard(),
          count: 0,
          maxCopies: 0,
          onAdd: () => adds++,
          onRemove: () => removes++,
        );
        final bannedTag = tester.widget<RealmTag>(
          find.byKey(const ValueKey('corsair_decks_pool_status_EX-001')),
        );
        expect(bannedTag.tone, RealmTone.bad);
        expect(find.text('Banned'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('corsair_decks_pool_pips_EX-001')),
          findsNothing,
        );
        expect(
          (tileDecoration(tester).border! as Border).top.color,
          lightColors.danger,
        );
        expect(tileDecoration(tester).color, lightColors.sunken);
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_remove_EX-001')),
        );
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_add_EX-001')),
        );
        expect(removes, 3);
        expect(adds, 4);

        // Banned with existing copies (2/0): - enabled, raised surface.
        await pumpTile(
          tester,
          card: fullCard(),
          count: 2,
          maxCopies: 0,
          onAdd: () => adds++,
          onRemove: () => removes++,
        );
        expect(tileDecoration(tester).color, lightColors.raised);
        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_pool_remove_EX-001')),
        );
        expect(removes, 4);
      },
    );

    testWidgets('shows less on a phone, and opens the rest by keyboard', (
      tester,
    ) async {
      await pumpTile(
        tester,
        card: fullCard(),
        count: 4,
        maxCopies: 4,
        size: const Size(390, 844),
      );
      expect(find.text('Power 4000'), findsOneWidget);
      expect(find.text('Vanguard'), findsNothing);
      for (final button in ['add', 'remove']) {
        final size = tester.getSize(
          find.byKey(ValueKey('corsair_decks_pool_${button}_EX-001')),
        );
        expect(size.shortestSide, greaterThanOrEqualTo(48));
      }

      Focus.of(tester.element(find.text('Harbor Vanguard'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final details = find.byKey(const ValueKey('corsair_decks_card_details'));
      for (final text in ['Vanguard', 'Fleet', '[Trigger] Draw 1 card.']) {
        expect(
          find.descendant(of: details, matching: find.text(text)),
          findsOneWidget,
        );
      }
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_card_details_close')),
      );
      await tester.pumpAndSettle();
      expect(details, findsNothing);
    });

    testWidgets('fits a small phone with doubled text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpTile(
        tester,
        card: fullCard(colors: const {.red, .blue}),
        count: 2,
        maxCopies: 4,
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('propagates custom keyPrefix to all child keys', (
      tester,
    ) async {
      await pumpTile(
        tester,
        card: fullCard(),
        count: 4,
        maxCopies: 4,
        keyPrefix: 'custom_tile',
      );
      expect(
        find.byKey(const ValueKey('custom_tile_accent_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_status_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_cost_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_power_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_counter_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_trigger_badge_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_trigger_text_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_keyword_EX-001_rush')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_trait_EX-001_Vanguard')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_traits_more_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_remove_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_count_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_add_EX-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('custom_tile_pips_EX-001')),
        findsOneWidget,
      );
    });

    for (final brightness in Brightness.values) {
      for (final seed in const [0xFF1565C0, 0xFF8E24AA]) {
        for (final size in const [Size(1280, 800), Size(390, 844)]) {
          testWidgets(
            'renders cleanly in ${brightness.name} mode '
            '(seed=${seed.toRadixString(16)}, ${size.width.toInt()}x${size.height.toInt()})',
            (tester) async {
              await pumpTile(
                tester,
                card: fullCard(colors: const {.red, .blue}),
                count: 2,
                maxCopies: 4,
                brightness: brightness,
                seed: seed,
                size: size,
              );
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  });
}

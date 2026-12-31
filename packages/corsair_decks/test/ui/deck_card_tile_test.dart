import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
    VoidCallback? onAddPlayset,
    VoidCallback? onRemove,
    DeckArtBuilder? art,
    double width = 200,
    bool isSmall = false,
    bool marksChosen = true,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: VenueBranding(name: 'Example Arena', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: .topLeft,
              child: SizedBox(
                width: width,
                child: DeckCardTile(
                  card: card,
                  count: count,
                  maxCopies: maxCopies,
                  onAdd: onAdd ?? () {},
                  onAddPlayset: onAddPlayset ?? () {},
                  onRemove: onRemove ?? () {},
                  art: art,
                  isSmall: isSmall,
                  marksChosen: marksChosen,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  RealmColors colorsFor({required Brightness brightness, required int seed}) =>
      RealmColors.of(Color(seed), brightness);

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
    Finder part(String name) =>
        find.byKey(ValueKey('corsair_decks_pool_$name'));

    testWidgets('draws a card without a picture as text', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpTile(
        tester,
        card: fullCard(colors: const {.red, .blue}),
        count: 1,
        maxCopies: 4,
      );
      for (final text in [
        '3',
        '4000',
        'Harbor Vanguard',
        'EX-001 • Character',
        'Counter +1000',
        '1/4',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      for (final text in [
        'Draw 1 card when this Character enters play.',
        '[Trigger] Draw 1 card.',
      ]) {
        expect(_cardText(text), findsOneWidget, reason: text);
      }
      expect(
        find.descendant(
          of: part('accent_EX-001'),
          matching: find.byType(ColoredBox),
        ),
        findsNWidgets(2),
      );
      expect(
        find.bySemanticsLabel(
          'Harbor Vanguard (EX-001), Character, Cost 3, Power 4000, '
          'Counter +1000, 1 of 4 in the deck',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('puts the word for a trigger in front once', (tester) async {
      await pumpTile(
        tester,
        card: fullCard(triggerText: 'Recover 1 Life.'),
        count: 0,
        maxCopies: 4,
      );
      expect(_cardText('[Trigger] Recover 1 Life.'), findsOneWidget);
    });

    testWidgets('shows all of the picture, in the shape of a card', (
      tester,
    ) async {
      const picture = Key('picture');
      await pumpTile(
        tester,
        card: fullCard(),
        count: 0,
        maxCopies: 4,
        art: (_, _, _, _) => const SizedBox.expand(key: picture),
      );
      final size = tester.getSize(find.byKey(picture));
      expect(size.width / size.height, closeTo(480 / 670, 0.01));
      expect(find.text('Harbor Vanguard'), findsNothing);
    });

    for (final (count, max, status, canRemove, color) in [
      (0, 4, null, false, (RealmColors colors) => colors.line),
      (2, 4, null, true, (RealmColors colors) => colors.brand),
      (4, 4, null, true, (RealmColors colors) => colors.brand),
      (4, 1, 'Over limit', true, (RealmColors colors) => colors.danger),
      (0, 0, 'Banned', false, (RealmColors colors) => colors.line),
      (2, 0, 'Banned', true, (RealmColors colors) => colors.danger),
    ]) {
      testWidgets('shows $count of $max copies', (tester) async {
        var adds = 0;
        var removes = 0;
        await pumpTile(
          tester,
          card: fullCard(),
          count: count,
          maxCopies: max,
          onAdd: () => adds++,
          onRemove: () => removes++,
        );
        expect(find.text('$count/$max'), findsOneWidget);
        expect(
          part('status_EX-001'),
          status == null ? findsNothing : findsOneWidget,
        );
        if (status != null) expect(find.text(status), findsOneWidget);
        final frame = tester.widget<DecoratedBox>(part('frame_EX-001'));
        expect(
          ((frame.decoration as BoxDecoration).border! as Border).top.color,
          color(colorsFor(brightness: .light, seed: 0xFF1565C0)),
        );

        // Also when there are enough, because the deck then says why not.
        await tester.tap(part('add_EX-001'));
        expect(adds, 1);
        expect(
          part('remove_EX-001'),
          canRemove ? findsOneWidget : findsNothing,
        );
        if (canRemove) await tester.tap(part('remove_EX-001'));
        expect(removes, canRemove ? 1 : 0);
      });
    }

    testWidgets('marks a chosen card only where others are not', (
      tester,
    ) async {
      final colors = colorsFor(brightness: .light, seed: 0xFF1565C0);
      for (final (marks, count, color) in [
        (true, 2, colors.brand),
        (true, 4, colors.brand),
        (true, 0, colors.line),
        (false, 2, colors.line),
      ]) {
        await pumpTile(
          tester,
          card: fullCard(),
          count: count,
          maxCopies: 4,
          isSmall: true,
          marksChosen: marks,
        );
        final frame = tester.widget<DecoratedBox>(part('frame_EX-001'));
        expect(
          ((frame.decoration as BoxDecoration).border! as Border).top.color,
          color,
        );
        expect(
          part('count_EX-001'),
          count == 0 ? findsNothing : findsOneWidget,
        );
        if (count > 0) {
          expect(find.text(marks ? '$count/4' : '$count×'), findsOneWidget);
        }
      }
    });

    testWidgets('a click adds one, a right click four, a long press shows it', (
      tester,
    ) async {
      final added = <int>[];
      await pumpTile(
        tester,
        card: fullCard(),
        count: 0,
        maxCopies: 4,
        onAdd: () => added.add(1),
        onAddPlayset: () => added.add(4),
      );
      final details = find.byKey(const ValueKey('corsair_decks_card_details'));
      await tester.tap(part('card_EX-001'));
      await tester.tap(part('card_EX-001'));
      expect(added, [1, 1]);
      await tester.tap(part('card_EX-001'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(added, [1, 1, 4]);
      expect(details, findsNothing);
      await tester.longPress(part('card_EX-001'));
      await tester.pumpAndSettle();
      expect(details, findsOneWidget);
      expect(added, [1, 1, 4]);
    });

    testWidgets('has a button for all of the card under the mouse', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var adds = 0;
      await pumpTile(
        tester,
        card: fullCard(),
        count: 0,
        maxCopies: 4,
        width: 104,
        isSmall: true,
        onAdd: () => adds++,
      );
      expect(part('details_EX-001'), findsNothing);
      final mouse = await tester.createGesture(kind: .mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(part('card_EX-001')));
      await tester.pumpAndSettle();
      expect(part('details_EX-001'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(part('details_EX-001'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_card_details')),
        findsOneWidget,
      );
      expect(adds, 0);
      semantics.dispose();
    });

    testWidgets('opens everything about the card by keyboard', (tester) async {
      var adds = 0;
      await pumpTile(
        tester,
        card: fullCard(),
        count: 3,
        maxCopies: 4,
        onAdd: () => adds++,
      );
      Focus.of(tester.element(find.text('Harbor Vanguard'))).requestFocus();
      await tester.pumpAndSettle();
      expect(part('details_EX-001'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(adds, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final details = find.byKey(const ValueKey('corsair_decks_card_details'));
      expect(
        find.descendant(
          of: details,
          matching: _cardText('[Trigger] Draw 1 card.'),
        ),
        findsOneWidget,
      );
      for (final text in ['Vanguard', 'Fleet']) {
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

    for (final brightness in Brightness.values) {
      for (final seed in const [0xFF1565C0, 0xFF8E24AA]) {
        for (final (isSmall, width, textScale) in const [
          (false, 136.0, 1.0),
          (false, 172.0, 2.0),
          (true, 104.0, 1.0),
          (true, 104.0, 2.0),
        ]) {
          testWidgets('fits $width in ${brightness.name} with text x$textScale '
              '(${seed.toRadixString(16)})', (tester) async {
            final semantics = tester.ensureSemantics();
            tester.platformDispatcher.textScaleFactorTestValue = textScale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await pumpTile(
              tester,
              card: fullCard(colors: const {.red, .blue}),
              count: 2,
              maxCopies: 4,
              brightness: brightness,
              seed: seed,
              width: width,
              isSmall: isSmall,
            );
            expect(tester.takeException(), isNull);
            expect(find.text('2/4'), findsOneWidget);
            await expectLater(tester, meetsGuideline(textContrastGuideline));
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            semantics.dispose();
          });
        }
      }
    }
  });
}

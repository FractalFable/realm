import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Brightness brightness = .light,
    Size size = const Size(800, 600),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RealmApp(
        title: 'Test',
        branding: VenueBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF246BB2,
        ),
        brightness: brightness,
        home: SingleChildScrollView(child: child),
      ),
    );
  }

  testWidgets('a named button is found by its key and its identifier', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var presses = 0;
    await show(
      tester,
      NamedButton(
        name: 'go',
        label: 'Go',
        semanticsLabel: 'Go to the next match',
        icon: RealmIcons.sword,
        onPressed: () => presses++,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('go')));
    expect(presses, 1);
    expect(find.bySemanticsIdentifier('go'), findsOne);
    expect(find.bySemanticsLabel('Go to the next match'), findsOne);
    semantics.dispose();
  });

  testWidgets('a long list shows the rest only when asked', (tester) async {
    Widget list(int count) => LongListCard(
      name: 'list',
      icon: RealmIcons.cards,
      title: 'Cards',
      hint: 'By name',
      limit: 3,
      rows: [for (var i = 0; i < count; i++) Text('Row $i')],
      footer: const Text('Below'),
    );
    // One more line takes no more room than the button would.
    await show(tester, list(4));
    expect(find.textContaining('Row'), findsNWidgets(4));
    expect(find.byKey(const ValueKey('list_all')), findsNothing);

    await show(tester, list(5));
    expect(find.textContaining('Row'), findsNWidgets(3));
    expect(find.text('Below'), findsOne);
    await tester.tap(find.text('Show all 5'));
    await tester.pump();
    expect(find.textContaining('Row'), findsNWidgets(5));
    await tester.tap(find.text('Show fewer'));
    await tester.pump();
    expect(find.textContaining('Row'), findsNWidgets(3));
  });

  testWidgets('the words about an opponent are above its card on a phone', (
    tester,
  ) async {
    const opponent = OpponentCard(
      card: SizedBox(key: ValueKey('card'), height: 400),
      words: Text('Fight'),
    );
    await show(tester, opponent, size: const Size(390, 800));
    final card = find.byKey(const ValueKey('card'));
    expect(tester.getSize(card).width, 240);
    expect(
      tester.getBottomLeft(find.text('Fight')).dy,
      lessThan(tester.getTopLeft(card).dy),
    );
    await show(tester, opponent);
    expect(tester.getSize(card).width, 300);
    expect(
      tester.getTopLeft(find.text('Fight')).dx,
      greaterThan(tester.getTopRight(card).dx),
    );
  });

  testWidgets('broken hearts are what was lost', (tester) async {
    await show(
      tester,
      const RunStatusBar(
        status: [Hearts(left: 1, all: 3, label: '1 of 3 lives')],
        actions: [],
      ),
    );
    expect(find.byIcon(RealmIcons.heart), findsOne);
    expect(find.byIcon(RealmIcons.heartBreak), findsNWidgets(2));
  });

  testWidgets('counts cards with each counter, also with an unusual one', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(
      tester,
      const CounterCounts(
        name: 'counter',
        cards: {1000: 1, 500: 2},
        word: 'Counter',
      ),
    );
    for (final label in [
      '0 cards with no Counter',
      '2 cards with Counter +500',
      '1 card with Counter +1000',
      '0 cards with Counter +2000',
    ]) {
      expect(find.bySemanticsLabel(label), findsOne, reason: label);
    }
    semantics.dispose();
  });

  test(
    'each color of a card can be told apart, on a light and a dark page',
    () {
      for (final brightness in Brightness.values) {
        expect({
          for (final color in CardColor.values)
            cardColorAccent(color, brightness),
        }, hasLength(CardColor.values.length));
      }
      expect(cardColorsLabel(const {.red, .blue}), 'Red / Blue');
      expect(cardColorsLabel(const [.blue, .red]), 'Red / Blue');
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('a card without a picture says what is printed on it, on a '
        '${brightness.name} page', (tester) async {
      final card = buildStarterCatalog().manifest.cards.firstWhere(
        (card) => card.power != null && card.effectText.isNotEmpty,
      );
      await show(
        tester,
        SizedBox(
          width: 240,
          height: 335,
          child: CardAsText(
            card: card,
            words: const GameWords(),
            keyPrefix: 'card',
          ),
        ),
        brightness: brightness,
      );
      expect(find.text(card.name), findsOne);
      expect(find.text('${card.power}'), findsOne);
      expect(find.textContaining(card.printedId), findsOne);
      await show(
        tester,
        SizedBox(width: 100, height: 140, child: CardFallbackArt(card: card)),
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
    });
  }
}

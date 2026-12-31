import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final catalog = buildStarterCatalog();
  final cards = catalog.packs
      .expand((pack) => pack.cards)
      .where((card) => card.type != .leader)
      .toList();
  final withCounter = cards.firstWhere((card) => card.counter == 1000);
  final without = cards.firstWhere((card) => card.counter == 0);
  final leader = catalog.packs
      .expand((pack) => pack.cards)
      .firstWhere((card) => card.type == .leader);
  const with1000 = CounterHighlight(1000);
  const withNone = CounterHighlight(0);
  const with5000 = CounterHighlight(5000);

  Future<void> pump(
    WidgetTester tester, {
    Object deck = 'one',
    List<CardDefinition>? inDeck,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
  }) => tester.pumpWidget(
    RealmApp(
      title: 'Example Realm',
      branding: AppBranding(name: 'Example Arena', primaryColorArgb: seed),
      brightness: brightness,
      home: RealmPage(
        child: DeckHighlighter(
          deck: deck,
          cards: inDeck ?? [withCounter, without],
          child: Column(
            children: [
              for (final highlight in [with1000, withNone, with5000])
                HighlightSource(
                  key: ValueKey<DeckHighlight>(highlight),
                  highlight: highlight,
                  child: const SizedBox(width: 80, height: 40),
                ),
              for (final card in [withCounter, without, leader])
                HighlightedCard(
                  key: ValueKey(card.id),
                  card: card,
                  isLeader: card == leader,
                  child: const SizedBox(width: 40, height: 40),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  /// Whether the card with the counter, the one without, and the Leader are
  /// bright.
  List<bool> bright(WidgetTester tester) => [
    for (final card in [withCounter, without, leader])
      tester
              .widget<AnimatedOpacity>(
                find.descendant(
                  of: find.byKey(ValueKey(card.id)),
                  matching: find.byType(AnimatedOpacity),
                ),
              )
              .opacity ==
          1,
  ];

  Future<TestGesture> mouse(WidgetTester tester) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: const Offset(1, 590));
    return gesture;
  }

  Offset at(WidgetTester tester, DeckHighlight highlight) =>
      tester.getCenter(find.byKey(ValueKey<DeckHighlight>(highlight)));

  for (final (brightness, seed) in [
    (Brightness.light, 0xFF1565C0),
    (Brightness.dark, 0xFFB71C1C),
  ]) {
    testWidgets('dims the others under the mouse, $brightness', (tester) async {
      await pump(tester, brightness: brightness, seed: seed);
      final gesture = await mouse(tester);
      expect(bright(tester), [true, true, true]);
      await gesture.moveTo(at(tester, with1000));
      await tester.pumpAndSettle();
      expect(bright(tester), [true, false, false]);
      await gesture.moveTo(at(tester, withNone));
      await tester.pumpAndSettle();
      expect(bright(tester), [false, true, false]);
      await gesture.moveTo(const Offset(1, 590));
      await tester.pumpAndSettle();
      expect(bright(tester), [true, true, true]);
    });
  }

  testWidgets('a number without cards dims nothing', (tester) async {
    await pump(tester);
    final gesture = await mouse(tester);
    await gesture.moveTo(at(tester, with5000));
    await tester.pumpAndSettle();
    expect(bright(tester), [true, true, true]);
    await tester.tap(find.byKey(const ValueKey<DeckHighlight>(with5000)));
    await tester.pumpAndSettle();
    expect(bright(tester), [true, true, true]);
  });

  testWidgets('a tap keeps it, and the mouse can look at others', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey<DeckHighlight>(with1000)));
    await tester.pumpAndSettle();
    expect(bright(tester), [true, false, false]);
    final gesture = await mouse(tester);
    await gesture.moveTo(at(tester, withNone));
    await tester.pumpAndSettle();
    expect(bright(tester), [false, true, false]);
    await gesture.moveTo(const Offset(1, 590));
    await tester.pumpAndSettle();
    expect(bright(tester), [true, false, false]);
    await tester.tap(find.byKey(const ValueKey<DeckHighlight>(with1000)));
    await tester.pumpAndSettle();
    expect(bright(tester), [true, true, true]);
  });

  testWidgets('nothing is kept for another deck or without its cards', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey<DeckHighlight>(with1000)));
    await pump(tester, deck: 'two');
    expect(bright(tester), [true, true, true]);

    await tester.tap(find.byKey(const ValueKey<DeckHighlight>(with1000)));
    await pump(tester, deck: 'two', inDeck: [without]);
    await pump(tester, deck: 'two');
    expect(bright(tester), [true, true, true]);
  });

  test('costs count as in the cost curve', () {
    expect(const CostHighlight(0).holds(null), isTrue);
    expect(const CounterHighlight(0).holds(null), isFalse);
    for (final card in cards) {
      final cost = card.cost ?? 0;
      expect(CostHighlight(cost > 7 ? 7 : cost).holds(card), isTrue);
      expect(CostHighlight(cost > 7 ? 6 : cost + 1).holds(card), isFalse);
    }
  });
}

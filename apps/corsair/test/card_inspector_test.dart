import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final preview = find.byKey(const ValueKey('corsair_card_preview'));

  Future<BuildContext> open(WidgetTester tester, String at) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies.offline(storage: MemoryAppStorage()),
        initialLocation: at,
      ),
    );
    await tester.pumpAndSettle();
    return tester.element(find.byType(CardMentionPage).first);
  }

  Future<TestGesture> mouseAt(WidgetTester tester, Offset place) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(place);
    await tester.pump(CardPreviewHost.delay);
    await tester.pump();
    return mouse;
  }

  testWidgets('a missing card gets large below the mouse, and opens on a tap', (
    tester,
  ) async {
    final context = await open(tester, CorsairRoutes.cardLists);
    final deck = buildStarterDeck(.red);
    final id = deck.mainDeck.first.cardId;
    if (!context.mounted) return;
    final closed = showMissingCardsDialog(
      context,
      deck: deck,
      catalog: catalog,
    );
    await tester.pumpAndSettle();
    final row = find.byKey(ValueKey('corsair_lists_missing_card_$id'));
    final mouse = await mouseAt(tester, tester.getCenter(row));
    expect(
      find.descendant(
        of: preview,
        matching: find.text(catalog.require(id).nameWithId),
      ),
      findsOneWidget,
    );
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(preview, findsNothing);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(CardDetailSheet), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      Navigator.of(context, rootNavigator: true).pop();
      await tester.pumpAndSettle();
    }
    await closed;
  });

  testWidgets('a card in a sentence stays large while the screen changes', (
    tester,
  ) async {
    final card = catalog.require(buildStarterDeck(.red).mainDeck.first.cardId);
    final context = await open(tester, CorsairRoutes.cardLists);
    if (!context.mounted) return;
    final inspector = CardInspectorScope.maybeOf(context)!;
    late StateSetter change;
    await tester.pumpWidget(
      CardInspectorScope(
        inspector: inspector,
        child: WidgetsApp(
          color: const Color(0xFF000000),
          builder: (_, _) => Overlay.wrap(
            child: CardMentionPage(
              child: StatefulBuilder(
                builder: (_, setState) {
                  change = setState;
                  return Align(
                    alignment: .topLeft,
                    child: TextWithCardNames([
                      (text: card.nameWithId, card: card),
                      (text: ' for nothing', card: null),
                    ], style: const TextStyle(fontSize: 20)),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await mouseAt(tester, const Offset(30, 10));
    expect(preview, findsOneWidget);
    change(() {});
    await tester.pump();
    await tester.pump();
    expect(preview, findsOneWidget);
    await mouse.moveTo(const Offset(30, 400));
    await tester.pump();
    await tester.pump();
    expect(preview, findsNothing);
  });
}

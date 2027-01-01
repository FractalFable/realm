import 'dart:async';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final preview = find.byKey(const ValueKey('corsair_card_preview'));

  Future<void> open(WidgetTester tester, String at) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies.offline(storage: MemoryAppStorage()),
        initialLocation: at,
      ),
    );
    await tester.pumpAndSettle();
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
    await open(tester, CorsairRoutes.cardLists);
    final deck = buildStarterDeck(.red);
    final id = deck.mainDeck.first.cardId;
    final name = catalog.require(id).nameWithId;
    unawaited(
      showMissingCardsDialog(
        tester.element(find.byType(CardMentionPage).first),
        deck: deck,
        catalog: catalog,
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(ValueKey('corsair_lists_missing_card_$id'));
    final mouse = await mouseAt(tester, tester.getCenter(row));
    expect(
      find.descendant(of: preview, matching: find.text(name)),
      findsOneWidget,
    );
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(preview, findsNothing);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(CardDetailSheet), findsOneWidget);
  });

  testWidgets('its name can still be selected with the mouse and copied', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await open(tester, CorsairRoutes.cardLists);
    final deck = buildStarterDeck(.red);
    final card = catalog.require(deck.mainDeck.first.cardId);
    unawaited(
      showMissingCardsDialog(
        tester.element(find.byType(CardMentionPage).first),
        deck: deck,
        catalog: catalog,
      ),
    );
    await tester.pumpAndSettle();
    final place = tester.getRect(
      find.descendant(
        of: find.byKey(ValueKey('corsair_lists_missing_card_${card.id}')),
        matching: find.text(card.name),
      ),
    );
    final mouse = await tester.startGesture(
      place.centerLeft + const Offset(1, 0),
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(place.center);
    await tester.pump();
    await mouse.moveTo(place.centerRight + const Offset(2, 0));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.byType(CardDetailSheet), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(copied, card.name);
  });

  testWidgets('a card in a sentence stays large while the screen changes', (
    tester,
  ) async {
    final cards = [
      for (final entry in buildStarterDeck(.red).mainDeck.take(2))
        catalog.require(entry.cardId),
    ];
    await open(tester, CorsairRoutes.cardLists);
    final inspector = CardInspectorScope.maybeOf(
      tester.element(find.byType(CardMentionPage).first),
    )!;
    var card = cards.first;
    var minutes = 3;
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
                  return Column(
                    crossAxisAlignment: .start,
                    children: [
                      TextWithCardNames([
                        (text: card.nameWithId, card: card),
                        (text: ' for nothing', card: null),
                      ], style: const TextStyle(fontSize: 20)),
                      Text('$minutes minutes left'),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    Finder large(CardDefinition card) =>
        find.descendant(of: preview, matching: find.text(card.nameWithId));
    final mouse = await mouseAt(tester, const Offset(30, 10));
    expect(large(cards.first), findsOneWidget);
    // News of a search come several times per second.
    for (; minutes > 0; minutes--) {
      change(() {});
      await tester.pump();
      await tester.pump();
      expect(large(cards.first), findsOneWidget);
    }
    change(() => card = cards.last);
    await tester.pump();
    await tester.pump(CardPreviewHost.delay);
    await tester.pump();
    expect(large(cards.last), findsOneWidget);
    await mouse.moveTo(const Offset(30, 400));
    await tester.pump();
    await tester.pump();
    expect(preview, findsNothing);
  });
}

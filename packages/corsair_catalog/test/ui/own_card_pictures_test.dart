import 'dart:convert';
import 'dart:typed_data';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// One pixel.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
  'awAAAABJRU5ErkJggg==',
);

/// What a card does, in the look of a printed one.
Finder _cardText(String text) => find.byWidgetPredicate(
  (widget) => switch (widget) {
    EffectText(text: final shown) ||
    TriggerText(text: final shown) => shown == text,
    _ => false,
  },
);

void main() {
  final catalog = buildStarterCatalog();
  final [card, other, ...] = catalog.byId.values.toList();

  Future<void> open(WidgetTester tester, Uint8List file, Widget child) =>
      tester.runAsync(() async {
        await tester.pumpWidget(
          OwnCardPictures(
            pictureOf: (shown) => shown == card ? MemoryImage(file) : null,
            actionsFor: (card) => Text('Choose for ${card.id}'),
            child: RealmApp(
              title: 'Example Realm',
              branding: AppBranding(
                name: 'Example',
                primaryColorArgb: 0xFF1565C0,
              ),
              home: RealmPage(child: child),
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });

  testWidgets('an own picture shows instead of the original', (tester) async {
    await open(
      tester,
      _png,
      Column(
        children: [
          for (final shown in [card, other])
            SizedBox.square(
              dimension: 90,
              child: CorsairCardArt(
                card: shown,
                catalog: catalog,
                fallback: Text('Original ${shown.id}'),
              ),
            ),
        ],
      ),
    );
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.text('Original ${card.id}'), findsNothing);
    expect(find.text('Original ${other.id}'), findsOneWidget);
  });

  testWidgets('a damaged one leaves the original', (tester) async {
    await open(
      tester,
      Uint8List.fromList([1, 2]),
      CorsairCardArt(
        card: card,
        catalog: catalog,
        fallback: Text('Original ${card.id}'),
      ),
    );
    expect(find.text('Original ${card.id}'), findsOneWidget);
  });

  testWidgets('the details of a card have the buttons', (tester) async {
    await open(tester, _png, CardDetailSheet(card: card, catalog: catalog));
    expect(find.text('Choose for ${card.id}'), findsOneWidget);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('the details have what each upgrade does on its own', (
    tester,
  ) async {
    final upgrades = standardUpgrades.take(2).toList();
    final better = upgradedCard(card, upgrades);
    await open(tester, _png, CardDetailSheet(card: better, catalog: catalog));
    for (final text in [
      if (card.effectText.isNotEmpty) card.effectText,
      for (final upgrade in upgrades) upgrade.text,
    ]) {
      expect(_cardText(text), findsOneWidget, reason: text);
    }
    for (final upgrade in upgrades) {
      expect(find.text('Upgrade: ${upgrade.name}'), findsOneWidget);
    }
  });

  testWidgets('the details show the whole picture, beside the text if there is '
      'room', (tester) async {
    addTearDown(tester.view.reset);
    for (final (width, isBeside) in [(390.0, false), (960.0, true)]) {
      tester.view
        ..physicalSize = Size(width, 820)
        ..devicePixelRatio = 1;
      await open(tester, _png, CardDetailSheet(card: card, catalog: catalog));
      final picture = tester.getRect(find.byType(CorsairCardArt));
      expect(picture.width / picture.height, closeTo(cardAspectRatio, 0.001));
      // This one is a square, and nothing of it is cut.
      expect(
        tester.widget<RawImage>(find.byType(RawImage)).fit,
        BoxFit.contain,
      );
      final buttons = tester.getRect(find.text('Choose for ${card.id}'));
      expect(buttons.left > picture.right, isBeside);
      expect(buttons.top > picture.bottom, !isBeside);
    }
  });

  testWidgets('without a picture, the details have only a low drawn one', (
    tester,
  ) async {
    await open(tester, _png, CardDetailSheet(card: other, catalog: catalog));
    expect(find.byType(RawImage), findsNothing);
    expect(tester.getSize(find.byType(CorsairCardArt)).height, 144);
  });

  testWidgets('a card in the catalog shows only its picture', (tester) async {
    Widget tile(CardDefinition card) => Center(
      child: SizedBox(
        width: 240,
        height: 240 / cardAspectRatio,
        child: CorsairCardTile(card: card, catalog: catalog, onTap: () {}),
      ),
    );
    await open(tester, _png, tile(card));
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.text(card.name), findsNothing);
    expect(find.bySemanticsLabel(card.nameWithId), findsOneWidget);
    // Without a picture, all that a player looks for is written.
    await open(tester, _png, tile(other));
    expect(find.text(other.name), findsOneWidget);
    expect(find.textContaining(other.printedId), findsOneWidget);
    expect(_cardText(other.effectText), findsOneWidget);
  });
}

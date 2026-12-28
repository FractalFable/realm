import 'dart:convert';
import 'dart:typed_data';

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
}

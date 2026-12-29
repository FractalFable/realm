import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final card = CardDefinition(
    id: 'TP01-001',
    name: 'Aurelia Vanguard',
    type: .leader,
    colors: const {.red},
    life: 4,
    power: 5000,
    imagePath: 'one.png',
  );
  final catalog = CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'test-pack',
      name: 'Test Pack',
      version: '1.0.0',
      imageBaseUrl: Uri.parse('https://example.com/cards/'),
      cards: [card],
    ),
  );

  testWidgets('every picture of a card is asked for by the player', (
    tester,
  ) async {
    Future<void> show(Widget Function(BuildContext) build) => tester.pumpWidget(
      CardPictureHeaders(
        headersFor: (url) => {'cookie': 'for ${url.path}'},
        child: RealmApp(
          title: 'Test',
          branding: AppBranding(name: 'Test', primaryColorArgb: 0xFF1D4ED8),
          home: RealmPage(child: Builder(builder: build)),
        ),
      ),
    );
    void expectHeaders() {
      final picture = tester.widget<Image>(find.byType(Image).last);
      final image = picture.image as NetworkImage;
      expect(image.url, 'https://example.com/cards/one.png');
      expect(image.headers, {'cookie': 'for /cards/one.png'});
    }

    await show(
      (_) => CorsairCardArt(
        card: card,
        catalog: catalog,
        fallback: const SizedBox(),
      ),
    );
    expectHeaders();

    await show(
      (context) => CorsairCardFrame(
        card: card,
        catalog: catalog,
        onTap: () =>
            CardDetailSheet.show(context, card: card, catalog: catalog),
      ),
    );
    expectHeaders();
    await tester.tap(find.byType(CorsairCardFrame));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(2));
    expectHeaders();
  });

  testWidgets('a tint is on the picture itself, and not without one', (
    tester,
  ) async {
    for (final tint in const [null, Color(0x59808080)]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: CorsairCardArt(
            card: card,
            catalog: catalog,
            fallback: const SizedBox(),
            tint: tint,
          ),
        ),
      );
      final picture = tester.widget<Image>(find.byType(Image));
      expect(picture.color, tint);
      expect(
        picture.colorBlendMode,
        tint == null ? null : BlendMode.saturation,
      );
    }
  });
}

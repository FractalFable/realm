import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_meta/src/ui/helper_cards.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  testWidgets('the badge covers no text of a card without a picture', (
    tester,
  ) async {
    final catalog = buildDefaultCorsairCatalog();
    final card = catalog.require('EX01-001');
    await tester.pumpWidget(
      RealmApp(
        title: 'Test',
        branding: VenueBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF246BB2,
        ),
        home: Center(
          child: SizedBox(
            width: 125,
            child: HelperCard(
              card: card,
              copies: 'Leader',
              words: catalog.words,
              art: (_, _, drawn) => drawn,
              onOpen: () {},
            ),
          ),
        ),
      ),
    );
    final badge = tester.getRect(find.text('Leader'));
    final name = tester.getRect(find.text(card.name).first);
    expect(badge.bottom, lessThan(name.top));
    expect(
      badge.top,
      greaterThan(tester.getRect(find.text('${card.power}')).bottom - 4),
    );
  });
}

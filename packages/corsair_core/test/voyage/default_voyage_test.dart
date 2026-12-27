import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/src/voyage/default_voyage.dart';
import 'package:test/test.dart';

void main() {
  test('the built-in content fits the built-in cards', () {
    final catalog = buildDefaultCorsairCatalog();
    expect(defaultVoyage.problemWith(catalog), isNull);
    for (var sea = 1; sea <= voyageSeas; sea++) {
      for (final kind in FightKind.values) {
        expect(
          defaultVoyage.opponents.where(
            (opponent) =>
                opponent.kind == kind &&
                (opponent.sea == null || opponent.sea == sea),
          ),
          hasLength(greaterThanOrEqualTo(2)),
        );
      }
    }
    for (final card in defaultVoyage.cards) {
      expect(card.isUnscripted, isFalse, reason: card.id);
    }
  });
}

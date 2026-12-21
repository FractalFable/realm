import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('lists the 14 EU Annex II allergens in order', () {
    expect(Allergen.values.map((a) => a.name), [
      'gluten',
      'crustaceans',
      'eggs',
      'fish',
      'peanuts',
      'soybeans',
      'milk',
      'nuts',
      'celery',
      'mustard',
      'sesame',
      'sulphites',
      'lupin',
      'molluscs',
    ]);
  });

  test('has an English and a Slovenian label for each', () {
    for (final allergen in Allergen.values) {
      expect(allergen.label.translations.keys, ['en', 'sl']);
      expect(Allergen.fromName(allergen.name), allergen);
    }
  });

  test('rejects unknown names', () {
    expect(() => Allergen.fromName('kiwi'), throwsArgumentError);
  });
}

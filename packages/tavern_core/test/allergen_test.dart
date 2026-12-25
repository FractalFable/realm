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

  test('has a label in every language of the guests', () {
    for (final allergen in Allergen.values) {
      expect(
        allergen.label.translations.keys,
        GuestLanguage.values.map((language) => language.name),
      );
      expect(Allergen.fromName(allergen.name), allergen);
    }
  });

  test('no label means one allergen here and another one there', () {
    final meanings = <String, Set<Allergen>>{};
    for (final allergen in Allergen.values) {
      for (final label in allergen.label.translations.values) {
        (meanings[label.toLowerCase()] ??= {}).add(allergen);
      }
    }
    expect(meanings.values.where((found) => found.length > 1), isEmpty);
  });

  test('rejects unknown names', () {
    expect(() => Allergen.fromName('kiwi'), throwsArgumentError);
  });
}

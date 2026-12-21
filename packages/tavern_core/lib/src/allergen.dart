import 'localized_text.dart';

/// The 14 allergens that EU Regulation 1169/2011 (Annex II) requires food
/// businesses to declare, in the regulation's order.
enum Allergen {
  gluten('Gluten', 'Gluten'),
  crustaceans('Crustaceans', 'Raki'),
  eggs('Eggs', 'Jajca'),
  fish('Fish', 'Ribe'),
  peanuts('Peanuts', 'Arašidi'),
  soybeans('Soybeans', 'Soja'),
  milk('Milk', 'Mleko'),
  nuts('Nuts', 'Oreščki'),
  celery('Celery', 'Zelena'),
  mustard('Mustard', 'Gorčica'),
  sesame('Sesame', 'Sezam'),
  sulphites('Sulphites', 'Sulfiti'),
  lupin('Lupin', 'Volčji bob'),
  molluscs('Molluscs', 'Mehkužci');

  const Allergen(this._en, this._sl);

  final String _en;
  final String _sl;

  /// Display name per language.
  LocalizedText get label => LocalizedText({'en': _en, 'sl': _sl});

  /// Parses an [Allergen] from its JSON [name].
  static Allergen fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'allergen', 'Unknown Allergen.');
  }
}

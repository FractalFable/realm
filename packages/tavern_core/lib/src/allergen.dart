import 'localized_text.dart';

/// The 14 allergens that EU Regulation 1169/2011 (Annex II) requires food
/// businesses to declare, in the regulation's order. The names are short forms of
/// those in the regulation, which exists in each of these languages.
enum Allergen {
  gluten('Gluten', 'Gluten', 'Gluten', 'Glutine', 'Gluten'),
  crustaceans('Crustaceans', 'Raki', 'Krebstiere', 'Crostacei', 'Rakovi'),
  eggs('Eggs', 'Jajca', 'Eier', 'Uova', 'Jaja'),
  fish('Fish', 'Ribe', 'Fisch', 'Pesce', 'Riba'),
  peanuts('Peanuts', 'Arašidi', 'Erdnüsse', 'Arachidi', 'Kikiriki'),
  soybeans('Soybeans', 'Soja', 'Soja', 'Soia', 'Soja'),
  milk('Milk', 'Mleko', 'Milch', 'Latte', 'Mlijeko'),
  nuts('Nuts', 'Oreščki', 'Schalenfrüchte', 'Frutta a guscio', 'Orašasto voće'),
  celery('Celery', 'Zelena', 'Sellerie', 'Sedano', 'Celer'),
  mustard('Mustard', 'Gorčica', 'Senf', 'Senape', 'Gorušica'),
  sesame('Sesame', 'Sezam', 'Sesam', 'Sesamo', 'Sezam'),
  sulphites('Sulphites', 'Sulfiti', 'Sulfite', 'Solfiti', 'Sulfiti'),
  lupin('Lupin', 'Volčji bob', 'Lupinen', 'Lupini', 'Lupina'),
  molluscs('Molluscs', 'Mehkužci', 'Weichtiere', 'Molluschi', 'Mekušci');

  const Allergen(this._en, this._sl, this._de, this._it, this._hr);

  final String _en;
  final String _sl;
  final String _de;
  final String _it;
  final String _hr;

  /// Display name per language.
  LocalizedText get label =>
      LocalizedText({'en': _en, 'sl': _sl, 'de': _de, 'it': _it, 'hr': _hr});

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

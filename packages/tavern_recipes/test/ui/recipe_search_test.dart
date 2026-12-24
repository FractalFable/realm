import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_recipes/src/ui/recipe_search.dart';
import 'package:tavern_recipes/tavern_recipes.dart';

import '../sample_recipes.dart';

void main() {
  test('searches names, ingredients and the menu', () {
    final book = RecipeBook(sampleRepository().recipes, sampleMenu);
    for (final (text, ids) in [
      ('', ['dough', 'old', 'tomato']),
      ('  ', ['dough', 'old', 'tomato']),
      ('struk', ['old']),
      ('Onion tom', ['tomato']),
      ('juha', ['tomato']),
      ('boil', <String>[]), // Steps have too many common words.
    ]) {
      expect(searchRecipes(book, text).map((r) => r.id), ids, reason: text);
    }
  });
}

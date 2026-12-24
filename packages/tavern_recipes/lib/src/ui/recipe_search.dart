import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/recipe_repository.dart';

/// The recipes in [book] that have every word of [text] in their name, their
/// ingredients, or what they are called on the menu. Capital letters and the
/// marks on letters do not matter, because they are slow to type on a phone.
List<RecipeDto> searchRecipes(RecipeBook book, String text) {
  final words = _plain(text).split(RegExp(r'\s+'));
  return [
    for (final recipe in book.recipes)
      if (_plain(
            [
              recipe.name,
              ...recipe.ingredients,
              ...?book.itemOf(recipe)?.name.translations.values,
            ].join('\n'),
          )
          case final haystack when words.every(haystack.contains))
        recipe,
  ];
}

String _plain(String text) => text.toLowerCase().replaceAllMapped(
  RegExp('[$_marked]'),
  (match) => _unmarked[_marked.indexOf(match[0]!)],
);

const _marked = 'čćšžđáàâäãåéèêëíìîïóòôöõúùûüñç';
const _unmarked = 'ccszdaaaaaaeeeeiiiiooooouuuunc';

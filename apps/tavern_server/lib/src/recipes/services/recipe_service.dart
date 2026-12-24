import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/recipe_repository.dart';

/// Keeps how staff make things.
class RecipeService(final RecipeRepository _recipes) {
  /// All recipes, by name.
  Future<RecipesDto> load() => _recipes.load();

  /// Adds or changes a recipe.
  ///
  /// The item that it makes does not have to be on the menu, because it can be
  /// taken off at any time, and come back with an import.
  Future<ApiResult<void>> save(SaveRecipeRequest request) async {
    final itemId = request.itemId;
    final typedMakes = request.makes;
    final name = normalizeRecipeName(request.name);
    final makes = typedMakes == null ? null : normalizeRecipeYield(typedMakes);
    final ingredients = normalizeRecipeIngredients(request.ingredients);
    final steps = normalizeRecipeSteps(request.steps);
    final errors = {
      if (name == null) 'name': 'invalid',
      if (itemId != null &&
          (itemId.trim().isEmpty || itemId.contains('\u0000')))
        'itemId': 'invalid',
      if (typedMakes != null && makes == null) 'makes': 'invalid',
      if (ingredients == null) 'ingredients': 'invalid',
      if (steps == null) 'steps': 'invalid',
    };
    if (name == null ||
        ingredients == null ||
        steps == null ||
        errors.isNotEmpty) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Check ${errors.keys.join(', ')}.',
          fieldErrors: errors,
        ),
      );
    }
    return await _recipes.save(
      SaveRecipeRequest(
        id: request.id,
        name: name,
        itemId: itemId,
        makes: makes,
        ingredients: ingredients,
        steps: steps,
      ),
    );
  }

  /// Removes a recipe.
  Future<ApiResult<void>> delete(String id) => _recipes.delete(id);
}

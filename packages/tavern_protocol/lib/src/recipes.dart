import 'package:meta/meta.dart';

import 'json_fields.dart';

/// How staff make something.
@immutable
class RecipeDto({
  required final String id,
  required final String name,

  /// The item on the menu that this makes, or `null` for something like a
  /// sauce. The item can be gone from the menu.
  required final String? itemId,

  /// How much it makes, such as `4 portions`, or `null`.
  required final String? makes,
  required List<String> ingredients,
  required List<String> steps,
}) {
  /// Decodes a [RecipeDto] from JSON.
  factory RecipeDto.fromJson(Map<String, Object?> json) => RecipeDto(
    id: field(json, 'id'),
    name: field(json, 'name'),
    itemId: field(json, 'itemId'),
    makes: field(json, 'makes'),
    ingredients: _linesField(json, 'ingredients'),
    steps: _linesField(json, 'steps'),
  );

  /// Each with its amount, such as `200 g flour`.
  final List<String> ingredients = List.unmodifiable(ingredients);

  /// What to do, in order. Can be empty.
  final List<String> steps = List.unmodifiable(steps);

  /// Serializes this recipe to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'itemId': ?itemId,
    'makes': ?makes,
    'ingredients': ingredients,
    'steps': steps,
  };

  @override
  bool operator ==(Object other) =>
      other is RecipeDto &&
      other.id == id &&
      other.name == name &&
      other.itemId == itemId &&
      other.makes == makes &&
      listEquals(other.ingredients, ingredients) &&
      listEquals(other.steps, steps);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    itemId,
    makes,
    Object.hashAll(ingredients),
    Object.hashAll(steps),
  );

  @override
  String toString() => 'RecipeDto(${toJson()})';
}

/// All recipes of the venue.
@immutable
class RecipesDto(List<RecipeDto> recipes) {
  /// Decodes a [RecipesDto] from JSON.
  factory RecipesDto.fromJson(Map<String, Object?> json) =>
      RecipesDto(listField(json, 'recipes', RecipeDto.fromJson));

  /// By name.
  final List<RecipeDto> recipes = List.unmodifiable(recipes);

  /// Serializes the recipes to JSON.
  Map<String, Object?> toJson() => {
    'recipes': [for (final recipe in recipes) recipe.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is RecipesDto && listEquals(other.recipes, recipes);

  @override
  int get hashCode => Object.hashAll(recipes);
}

/// Adds a recipe, or changes everything about one.
@immutable
class const SaveRecipeRequest({
  /// The recipe to change, or `null` for a new one.
  required final String? id,
  required final String name,
  required final String? itemId,
  required final String? makes,
  required final List<String> ingredients,
  required final List<String> steps,
}) {
  /// Decodes a [SaveRecipeRequest] from JSON.
  factory SaveRecipeRequest.fromJson(Map<String, Object?> json) =>
      SaveRecipeRequest(
        id: field(json, 'id'),
        name: field(json, 'name'),
        itemId: field(json, 'itemId'),
        makes: field(json, 'makes'),
        ingredients: _linesField(json, 'ingredients'),
        steps: _linesField(json, 'steps'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name,
    'itemId': ?itemId,
    'makes': ?makes,
    'ingredients': ingredients,
    'steps': steps,
  };
}

/// Names one recipe.
@immutable
class const RecipeIdRequest(final String id) {
  /// Decodes a [RecipeIdRequest] from JSON.
  factory RecipeIdRequest.fromJson(Map<String, Object?> json) =>
      RecipeIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

List<String> _linesField(Map<String, Object?> json, String key) =>
    listField<String, String>(json, key, (line) => line);

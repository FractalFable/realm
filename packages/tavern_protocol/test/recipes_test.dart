import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

RecipeDto _soup({
  String id = 'r1',
  String name = 'Tomato soup',
  String? itemId = 'soup',
  String? makes = '4 portions',
  List<String> ingredients = const ['1 kg tomatoes', '1 onion'],
  List<String> steps = const ['Chop.', 'Boil.'],
}) => RecipeDto(
  id: id,
  name: name,
  itemId: itemId,
  makes: makes,
  ingredients: ingredients,
  steps: steps,
);

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) => endpoint.decodeRequest(
  jsonDecode(jsonEncode(endpoint.encodeRequest(body))) as Map<String, Object?>,
);

void main() {
  test('recipes survive the trip', () {
    final recipes = RecipesDto([
      _soup(),
      _soup(id: 'r2', itemId: null, makes: null, steps: const []),
    ]);
    final json = jsonDecode(
      jsonEncode(getRecipes.encodeResponse(recipes)),
    ) as Map<String, Object?>;
    final received = getRecipes.decodeResponse(json);
    expect(received, recipes);
    expect(received.hashCode, recipes.hashCode);
    expect(() => received.recipes.first.steps.add('x'), throwsUnsupportedError);
  });

  test('recipes that differ in anything are not equal', () {
    for (final other in [
      _soup(id: 'r2'),
      _soup(name: 'Soup'),
      _soup(itemId: null),
      _soup(makes: null),
      _soup(ingredients: const ['1 onion', '1 kg tomatoes']),
      _soup(steps: const ['Chop.']),
    ]) {
      expect(other, isNot(_soup()));
      expect(RecipesDto([other]), isNot(RecipesDto([_soup()])));
    }
  });

  test('a damaged recipe names the field', () {
    for (final (field, value) in [
      ('id', null),
      ('name', 1),
      ('itemId', 1),
      ('makes', 4),
      ('ingredients', null),
      ('ingredients', [1]),
      ('steps', 'Chop.'),
    ]) {
      final json = {..._soup().toJson(), field: value};
      final refuses = throwsA(
        isA<ArgumentError>().having((e) => e.name, 'name', field),
      );
      expect(() => RecipeDto.fromJson(json), refuses, reason: '$value');
      if (field != 'id') {
        expect(() => SaveRecipeRequest.fromJson(json), refuses);
      }
    }
  });

  test('requests survive the trip', () {
    for (final (id, itemId, makes) in [
      (null, null, null),
      ('r1', 'soup', '4 portions'),
    ]) {
      final sent = _send(
        saveRecipe,
        SaveRecipeRequest(
          id: id,
          name: 'Tomato soup',
          itemId: itemId,
          makes: makes,
          ingredients: const ['1 onion'],
          steps: const ['Chop.'],
        ),
      );
      expect(
        (sent.id, sent.name, sent.itemId, sent.makes),
        (id, 'Tomato soup', itemId, makes),
      );
      expect(
        (sent.ingredients.single, sent.steps.single),
        ('1 onion', 'Chop.'),
      );
    }
    expect(_send(deleteRecipe, const RecipeIdRequest('r1')).id, 'r1');
  });
}

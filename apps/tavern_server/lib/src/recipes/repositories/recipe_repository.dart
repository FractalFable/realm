import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Reads and changes the venue's recipes in Postgres.
class RecipeRepository(final Pool<void> _database) {
  /// All recipes, by name.
  Future<RecipesDto> load() async {
    final rows = await _database.execute('''
SELECT id::text, name::text, item_id::text, makes::text, ingredients, steps
FROM recipes ORDER BY name COLLATE "und-x-icu", name''');
    return RecipesDto([
      for (final row in rows)
        RecipeDto(
          id: row[0]! as String,
          name: row[1]! as String,
          itemId: row[2] as String?,
          makes: row[3] as String?,
          ingredients: (row[4]! as List).cast(),
          steps: (row[5]! as List).cast(),
        ),
    ]);
  }

  /// Adds or changes a recipe.
  Future<ApiResult<void>> save(SaveRecipeRequest recipe) async {
    final id = recipe.id;
    if (id != null && !isUuid(id)) {
      return Err(_notFound);
    }
    try {
      final result = await _database.execute(
        Sql.named(
          id == null
              ? '''
INSERT INTO recipes (name, item_id, makes, ingredients, steps)
VALUES (@name:text, @item:text, @makes:text, @ingredients:_text, @steps:_text)'''
              : '''
UPDATE recipes SET name = @name:text, item_id = @item:text,
  makes = @makes:text, ingredients = @ingredients:_text, steps = @steps:_text
WHERE id = @id:uuid''',
        ),
        parameters: {
          'id': ?id,
          'name': recipe.name,
          'item': recipe.itemId,
          'makes': recipe.makes,
          'ingredients': recipe.ingredients,
          'steps': recipe.steps,
        },
      );
      return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
    } on UniqueViolationException catch (e) {
      if (e.constraintName != 'recipes_name_key') {
        rethrow;
      }
      return Err(_taken);
    }
  }

  /// Removes a recipe.
  Future<ApiResult<void>> delete(String id) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.execute(
      Sql.named('DELETE FROM recipes WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
  }
}

final _notFound = ApiError(code: .notFound, message: 'It is no longer there.');
final _taken = ApiError(
  code: .conflict,
  message: 'There is already a recipe with this name.',
  fieldErrors: const {'name': 'taken'},
);

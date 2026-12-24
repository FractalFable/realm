import 'package:realm_protocol/realm_protocol.dart';

import 'recipes.dart';

/// `GET /api/v1/recipes`: all recipes. Everyone who is signed in can call this.
const getRecipes = Endpoint<EmptyPayload, RecipesDto>.get(
  '/api/v1/recipes',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: RecipesDto.fromJson,
  encodeResponse: _encodeRecipes,
);

/// `POST /api/v1/recipes/save`: adds or changes a recipe. This and the one
/// below need an admin.
const saveRecipe = Endpoint<SaveRecipeRequest, EmptyPayload>.post(
  '/api/v1/recipes/save',
  decodeRequest: SaveRecipeRequest.fromJson,
  encodeRequest: _encodeSave,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/recipes/delete`: removes a recipe for good.
const deleteRecipe = Endpoint<RecipeIdRequest, EmptyPayload>.post(
  '/api/v1/recipes/delete',
  decodeRequest: RecipeIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeRecipes(RecipesDto value) => value.toJson();

Map<String, Object?> _encodeSave(SaveRecipeRequest value) => value.toJson();

Map<String, Object?> _encodeId(RecipeIdRequest value) => value.toJson();

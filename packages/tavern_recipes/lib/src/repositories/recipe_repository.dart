import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// The recipes, and the menu that they are for.
@immutable
class RecipeBook {
  /// Creates a book of [recipes] for [menu].
  const RecipeBook(this.recipes, this.menu);

  /// Every recipe, by name.
  final List<RecipeDto> recipes;

  /// What the venue sells, with the allergens.
  final MenuDto menu;

  /// What [recipe] makes, or `null` if that is not on the menu.
  MenuItemDto? itemOf(RecipeDto recipe) => recipe.itemId == null
      ? null
      : items.where((item) => item.id == recipe.itemId).firstOrNull;

  /// How to make the item called [itemId], by name.
  List<RecipeDto> recipesFor(String itemId) => [
    for (final recipe in recipes)
      if (recipe.itemId == itemId) recipe,
  ];

  /// Everything on the menu, in its order.
  Iterable<MenuItemDto> get items =>
      menu.categories.expand((category) => category.items);

  @override
  bool operator ==(Object other) =>
      other is RecipeBook &&
      RecipesDto(other.recipes) == RecipesDto(recipes) &&
      other.menu == menu;

  @override
  int get hashCode => Object.hash(Object.hashAll(recipes), menu);
}

/// Reads and changes the recipes. The server lets only admins change them.
abstract interface class RecipeRepository {
  /// Fetches the recipes and the menu.
  Future<ApiResult<RecipeBook>> fetch();

  /// Adds or changes a recipe.
  Future<ApiResult<void>> save(SaveRecipeRequest request);

  /// Removes a recipe.
  Future<ApiResult<void>> delete(String id);
}

/// Talks to the Tavern server.
final class ApiRecipeRepository implements RecipeRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiRecipeRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<RecipeBook>> fetch() async {
    final (recipes, menu) = await (
      _api.call(getRecipes, const EmptyPayload()),
      _api.call(getMenu, const EmptyPayload()),
    ).wait;
    return switch ((recipes, menu)) {
      (Ok(value: final recipes), Ok(value: final menu)) => Ok(
        RecipeBook(recipes.recipes, menu),
      ),
      (Err(:final error), _) || (_, Err(:final error)) => Err(error),
    };
  }

  @override
  Future<ApiResult<void>> save(SaveRecipeRequest request) =>
      _api.call(saveRecipe, request);

  @override
  Future<ApiResult<void>> delete(String id) =>
      _api.call(deleteRecipe, RecipeIdRequest(id));
}

/// Keeps recipes in memory. For tests and previews.
///
/// It neither sorts nor checks as the server does: put errors in [errors].
final class FakeRecipeRepository implements RecipeRepository {
  /// Creates a fake with [recipes] for [menu].
  FakeRecipeRepository({MenuDto? menu, this.recipes = const []})
    : menu = menu ?? MenuDto(categories: const []);

  /// What the venue sells.
  MenuDto menu;

  /// The recipes as they are now.
  List<RecipeDto> recipes;

  /// The answers to the next calls, whatever they are: an error, or `null` if
  /// the call works.
  final List<ApiError?> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  int _added = 0;

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<RecipeBook>> fetch() =>
      _answer(() => RecipeBook(recipes, menu));

  @override
  Future<ApiResult<void>> save(SaveRecipeRequest request) => _answer(() {
    final saved = RecipeDto(
      id: request.id ?? 'new-${++_added}',
      name: request.name,
      itemId: request.itemId,
      makes: request.makes,
      ingredients: request.ingredients,
      steps: request.steps,
    );
    recipes = [
      for (final recipe in recipes)
        if (recipe.id == request.id) saved else recipe,
      if (request.id == null) saved,
    ];
  });

  @override
  Future<ApiResult<void>> delete(String id) => _answer(() {
    recipes = [
      for (final recipe in recipes)
        if (recipe.id != id) recipe,
    ];
  });
}

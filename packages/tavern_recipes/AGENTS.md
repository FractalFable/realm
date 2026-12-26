# packages/tavern_recipes

- **Purpose**: Recipes for Tavern staff: everyone reads and searches them, admins write them.
- **Allowed deps**: `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol` (tests also `realm_core`).
- **Public API**: `lib/tavern_recipes.dart` (`RecipesScreen`, `readRecipesFor`, `RecipesCubit`, `RecipeBook`, `RecipeRepository`, `ApiRecipeRepository`, `FakeRecipeRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_recipes`.
- **Invariants**: The server decides who may do what, and `isAdmin` only hides what it would refuse; allergens come from the menu and are never typed into a recipe; saving keeps the link to an item that is gone from the menu, because an import can bring it back; a form stays open until the server has saved it; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.

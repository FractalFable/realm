import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/recipes_cubit.dart';
import '../repositories/recipe_repository.dart';
import 'recipe_controls.dart';
import 'recipe_dialogs.dart';
import 'recipes_strings.dart';

/// Fetches how to make an item on the menu, and shows all of it on top of the
/// page. An item can have several recipes, such as one for its sauce.
///
/// It calls [onRefused] when the server no longer accepts this person.
Future<void> readRecipesFor(
  BuildContext context, {
  required String itemId,
  required String itemName,
  required RecipeRepository repository,
  required void Function() onRefused,
}) => showRealmDialog(
  context: context,
  builder: (_) => BlocProvider(
    create: (_) {
      final recipes = RecipesCubit(repository, onRefused: onRefused);
      unawaited(recipes.load());
      return recipes;
    },
    child: _ItemRecipes(itemId, itemName),
  ),
);

class _ItemRecipes extends StatelessWidget {
  const _ItemRecipes(this.itemId, this.itemName);

  final String itemId;
  final String itemName;

  @override
  Widget build(BuildContext context) {
    final strings = RecipesStrings.of(context);
    final state = context.watch<RecipesCubit>().state;
    return RealmDialog(
      key: const ValueKey('tavern_recipes_item_dialog'),
      title: Text(itemName),
      content: SizedBox(
        width: 560,
        child: switch (state) {
          RecipesLoading() => Center(
            child: RealmSpinner(semanticsLabel: strings.loading),
          ),
          RecipesFailure(:final error) => Text(strings.explain(error)),
          RecipesReady(:final book) => _recipes(context, strings, book),
        },
      ),
      actions: [
        if (state is RecipesFailure)
          recipeControl(
            'retry_button',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: context.read<RecipesCubit>().load,
              child: Text(strings.retry),
            ),
          ),
        recipeControl(
          'close_button',
          (key) => RealmButton.quiet(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.close),
          ),
        ),
      ],
    );
  }

  Widget _recipes(
    BuildContext context,
    RecipesStrings strings,
    RecipeBook book,
  ) {
    final recipes = book.recipesFor(itemId);
    if (recipes.isEmpty) {
      return Text(strings.noneForItem);
    }
    return Column(
      crossAxisAlignment: .start,
      children: [
        for (final (index, recipe) in recipes.indexed) ...[
          if (index > 0) const RealmDivider(space: 32),
          if (recipes.length > 1 || recipe.name != itemName)
            Semantics(
              header: true,
              child: Text(recipe.name, style: context.texts.heading),
            ),
          RecipeText(recipe, book.itemOf(recipe), showsItemName: false),
        ],
      ],
    );
  }
}

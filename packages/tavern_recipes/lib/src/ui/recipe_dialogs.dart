import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'recipe_controls.dart';
import 'recipes_strings.dart';

/// Shows [recipe], which makes [item] on the menu.
Future<void> readRecipe(
  BuildContext context,
  RecipeDto recipe,
  MenuItemDto? item,
) => showDialog(
  context: context,
  builder: (context) {
    final strings = RecipesStrings.of(context);
    return AlertDialog(
      key: const ValueKey('tavern_recipes_read_dialog'),
      scrollable: true,
      title: Text(recipe.name),
      content: SizedBox(width: 560, child: RecipeText(recipe, item)),
      actions: [
        recipeControl(
          'close_button',
          (key) => TextButton(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.close),
          ),
        ),
      ],
    );
  },
);

/// How to make a recipe, without its name.
class RecipeText extends StatelessWidget {
  /// Creates the text of [recipe], which makes [item] on the menu.
  const RecipeText(
    this.recipe,
    this.item, {
    super.key,
    this.showsItemName = true,
  });

  /// What to show.
  final RecipeDto recipe;

  /// What it makes, or `null` if that is not on the menu.
  final MenuItemDto? item;

  /// Whether to name [item].
  final bool showsItemName;

  @override
  Widget build(BuildContext context) {
    final strings = RecipesStrings.of(context);
    // Large, because people read this while they work.
    final text = Theme.of(context).textTheme.bodyLarge;
    final allergens = [
      for (final allergen in Allergen.values)
        if (item?.allergens.contains(allergen) ?? false)
          allergen.label.resolve(strings.language),
    ];
    Widget line(String mark, String line) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: .start,
        children: [
          SizedBox(width: 32, child: Text(mark, style: text)),
          Expanded(child: Text(line, style: text)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: .start,
      children: [
        if (recipe.makes case final makes?)
          Text('${strings.makes}: $makes', style: text),
        if (item case final item?) ...[
          if (showsItemName)
            Text(
              '${strings.onMenu}: ${item.name.resolve(strings.language)}',
              style: text,
            ),
          Text(
            '${strings.allergens}: '
            '${allergens.isEmpty ? strings.noAllergens : allergens.join(', ')}',
            style: text,
          ),
        ],
        _heading(context, strings.ingredients),
        for (final ingredient in recipe.ingredients) line('•', ingredient),
        if (recipe.steps.isNotEmpty) _heading(context, strings.steps),
        for (final (index, step) in recipe.steps.indexed)
          line('${index + 1}.', step),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

/// Asks whether to delete the recipe called [name].
Future<bool> confirmDelete(BuildContext context, String name) async {
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = RecipesStrings.of(context);
      return AlertDialog(
        key: const ValueKey('tavern_recipes_delete_dialog'),
        scrollable: true,
        title: Text('${strings.delete}: $name'),
        content: Text(strings.deleteQuestion),
        actions: [
          recipeControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          recipeControl(
            'confirm_button',
            (key) => FilledButton(
              key: key,
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.delete),
            ),
          ),
        ],
      );
    },
  );
  return isSure ?? false;
}

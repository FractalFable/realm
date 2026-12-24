import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/recipes_cubit.dart';
import '../repositories/recipe_repository.dart';
import 'recipe_controls.dart';
import 'recipe_dialogs.dart';
import 'recipe_form.dart';
import 'recipe_search.dart';
import 'recipes_strings.dart';

/// The venue's recipes. Everyone can read them, and admins can change them.
///
/// Needs a [RecipesCubit] above it.
class RecipesScreen extends StatefulWidget {
  /// Creates the screen for an admin, or for someone else.
  const RecipesScreen({required this.isAdmin, super.key});

  /// Whether to show what only admins can do. The server checks it too.
  final bool isAdmin;

  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = RecipesStrings.of(context);
    return switch (context.watch<RecipesCubit>().state) {
      RecipesLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: strings.loading),
      ),
      RecipesFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            recipeControl(
              'retry_button',
              (key) => FilledButton(
                key: key,
                onPressed: context.read<RecipesCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
      RecipesReady(:final book) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListenableBuilder(
            listenable: _search,
            builder: (context, _) => _list(context, strings, book),
          ),
        ),
      ),
    };
  }

  Widget _list(BuildContext context, RecipesStrings strings, RecipeBook book) {
    final found = searchRecipes(book, _search.text);
    final message = switch (book.recipes) {
      [] => widget.isAdmin ? strings.emptyAdmin : strings.empty,
      _ when found.isEmpty => strings.noMatch,
      _ => null,
    };
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _header(context, strings, book)),
        if (book.recipes.isNotEmpty)
          SliverToBoxAdapter(child: _searchField(strings)),
        if (message != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(message, textAlign: .center),
            ),
          ),
        SliverList.builder(
          itemCount: found.length,
          itemBuilder: (context, index) => _Row(
            key: ValueKey('recipe ${found[index].id}'),
            book: book,
            recipe: found[index],
            isAdmin: widget.isAdmin,
          ),
        ),
      ],
    );
  }

  Widget _header(
    BuildContext context,
    RecipesStrings strings,
    RecipeBook book,
  ) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text(
          strings.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      Row(
        mainAxisSize: .min,
        spacing: 8,
        children: [
          recipeControl(
            'refresh_button',
            (key) => IconButton(
              key: key,
              tooltip: strings.refresh,
              icon: const Icon(Icons.refresh),
              onPressed: () => _refresh(context),
            ),
          ),
          if (widget.isAdmin)
            recipeControl(
              'add_button',
              (key) => FilledButton.icon(
                key: key,
                icon: const Icon(Icons.add),
                label: Text(strings.add),
                onPressed: () => editRecipe(context, book: book),
              ),
            ),
        ],
      ),
    ],
  );

  Widget _searchField(RecipesStrings strings) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: recipeControl(
      'search_field',
      (key) => TextField(
        key: key,
        controller: _search,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: strings.search,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _search.text.isEmpty
              ? null
              : recipeControl(
                  'clear_search_button',
                  (key) => IconButton(
                    key: key,
                    tooltip: strings.clearSearch,
                    icon: const Icon(Icons.clear),
                    onPressed: _search.clear,
                  ),
                ),
        ),
      ),
    ),
  );

  Future<void> _refresh(BuildContext context) async {
    final strings = RecipesStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<RecipesCubit>().refresh();
    if (error != null && !isRefusal(error)) {
      _say(messenger, strings.explain(error));
    }
  }
}

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

enum _Action { edit, delete }

class _Row extends StatelessWidget {
  const _Row({
    required this.book,
    required this.recipe,
    required this.isAdmin,
    super.key,
  });

  final RecipeBook book;
  final RecipeDto recipe;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final strings = RecipesStrings.of(context);
    final item = book.itemOf(recipe);
    final itemName = item?.name.resolve(strings.language);
    final details = [
      if (itemName != null && itemName != recipe.name) itemName,
      ?recipe.makes,
    ].join(' · ');
    return Row(
      children: [
        Expanded(
          child: recipeControl(
            'open_${recipe.id}',
            (key) => ListTile(
              key: key,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text(recipe.name),
              subtitle: details.isEmpty ? null : Text(details),
              onTap: () => readRecipe(context, recipe, item),
            ),
          ),
        ),
        if (isAdmin)
          recipeControl(
            'menu_${recipe.id}',
            (key) => PopupMenuButton<_Action>(
              key: key,
              tooltip: '${strings.actions}: ${recipe.name}',
              onSelected: (action) => _act(context, action),
              itemBuilder: (_) => [
                for (final (action, icon, label) in [
                  (_Action.edit, Icons.edit_outlined, strings.edit),
                  (_Action.delete, Icons.delete_outlined, strings.delete),
                ])
                  PopupMenuItem(
                    key: ValueKey('tavern_recipes_${action.name}'),
                    value: action,
                    child: Semantics(
                      identifier: 'tavern_recipes_${action.name}',
                      child: Row(
                        spacing: 12,
                        children: [
                          Icon(icon),
                          Flexible(child: Text(label)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _act(BuildContext context, _Action action) async {
    if (action == .edit) {
      return await editRecipe(context, book: book, recipe: recipe);
    }
    final strings = RecipesStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<RecipesCubit>();
    if (!await confirmDelete(context, recipe.name)) {
      return;
    }
    final result = await cubit.change((recipes) => recipes.delete(recipe.id));
    // The app checks who is signed in after a refusal, and these buttons go.
    if (result.errorOrNull case final error? when !isRefusal(error)) {
      _say(messenger, strings.explain(error));
    }
  }
}

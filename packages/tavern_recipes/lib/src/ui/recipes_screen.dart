import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/recipes_cubit.dart';
import '../repositories/recipe_repository.dart';
import 'recipe_controls.dart';
import 'recipe_dialogs.dart';
import 'recipe_search.dart';
import 'recipes_strings.dart';

/// The venue's recipes.
///
/// Needs a [RecipesCubit] above it.
class RecipesScreen extends StatefulWidget {
  /// Creates the screen.
  const RecipesScreen({super.key});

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
      [] => strings.empty,
      _ when found.isEmpty => strings.noMatch,
      _ => null,
    };
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _header(context, strings)),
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
          ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context, RecipesStrings strings) => Wrap(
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
      recipeControl(
        'refresh_button',
        (key) => IconButton(
          key: key,
          tooltip: strings.refresh,
          icon: const Icon(Icons.refresh),
          onPressed: () => _refresh(context),
        ),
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

class _Row extends StatelessWidget {
  const _Row({required this.book, required this.recipe, super.key});

  final RecipeBook book;
  final RecipeDto recipe;

  @override
  Widget build(BuildContext context) {
    final strings = RecipesStrings.of(context);
    final item = book.itemOf(recipe);
    final itemName = item?.name.resolve(strings.language);
    final details = [
      if (itemName != null && itemName != recipe.name) itemName,
      ?recipe.makes,
    ].join(' · ');
    return recipeControl(
      'open_${recipe.id}',
      (key) => ListTile(
        key: key,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        title: Text(recipe.name),
        subtitle: details.isEmpty ? null : Text(details),
        onTap: () => readRecipe(context, recipe, item),
      ),
    );
  }
}

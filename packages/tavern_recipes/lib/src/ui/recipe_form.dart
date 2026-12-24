import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/recipes_cubit.dart';
import '../repositories/recipe_repository.dart';
import 'recipe_controls.dart';
import 'recipes_strings.dart';

/// Opens the form for [recipe], or for a new one.
///
/// Needs a [RecipesCubit] above [context].
Future<void> editRecipe(
  BuildContext context, {
  required RecipeBook book,
  RecipeDto? recipe,
}) {
  final cubit = context.read<RecipesCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _RecipeForm(
      book: book,
      recipe: recipe,
      send: (request) => cubit.change((recipes) => recipes.save(request)),
    ),
  );
}

/// It stays open until the server has saved it, so that a lost connection loses
/// nobody's typing.
class _RecipeForm extends StatefulWidget {
  const _RecipeForm({
    required this.book,
    required this.recipe,
    required this.send,
  });

  final RecipeBook book;
  final RecipeDto? recipe;
  final Future<ApiResult<void>> Function(SaveRecipeRequest request) send;

  @override
  State<_RecipeForm> createState() => _RecipeFormState();
}

class _RecipeFormState extends State<_RecipeForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.recipe?.name);
  late final _makes = TextEditingController(text: widget.recipe?.makes);
  late final _ingredients = TextEditingController(
    text: widget.recipe?.ingredients.join('\n'),
  );
  late final _steps = TextEditingController(
    text: widget.recipe?.steps.join('\n'),
  );
  late String? _itemId = widget.recipe?.itemId;
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    for (final controller in [_name, _makes, _ingredients, _steps]) {
      controller.dispose();
    }
    super.dispose();
  }

  static List<String> _lines(String text) => const LineSplitter().convert(text);

  void _pickItem(String? id) {
    _itemId = id;
    final item = widget.book.items.where((item) => item.id == id).firstOrNull;
    if (item != null && _name.text.trim().isEmpty) {
      _name.text = item.name.resolve(RecipesStrings.of(context).language);
    }
  }

  Future<void> _save() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final result = await widget.send(
      .new(
        id: widget.recipe?.id,
        name: _name.text.trim(),
        itemId: _itemId,
        makes: normalizeRecipeYield(_makes.text),
        ingredients: normalizeRecipeIngredients(_lines(_ingredients.text))!,
        steps: normalizeRecipeSteps(_lines(_steps.text))!,
      ),
    );
    if (!mounted) {
      return;
    }
    // Someone who is no longer an admin has nothing to do here either.
    if (result.isOk || isRefusal(result.errorOrNull)) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _error = result.errorOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = RecipesStrings.of(context);
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_recipes_edit_dialog'),
        scrollable: true,
        title: Text(widget.recipe == null ? strings.add : strings.edit),
        content: SizedBox(
          width: 560,
          child: Form(
            key: _formKey,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
              child: AbsorbPointer(
                absorbing: _isBusy,
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    _itemField(strings),
                    _textField(
                      'name',
                      _name,
                      label: strings.name,
                      check: (text) => normalizeRecipeName(text) == null
                          ? strings.invalidName
                          : null,
                    ),
                    _textField(
                      'makes',
                      _makes,
                      label: strings.makesField,
                      hint: strings.makesExample,
                      check: (text) =>
                          text.trim().isNotEmpty &&
                              normalizeRecipeYield(text) == null
                          ? strings.invalidMakes
                          : null,
                    ),
                    _textField(
                      'ingredients',
                      _ingredients,
                      label: strings.ingredients,
                      hint: strings.ingredientsHint,
                      isLong: true,
                      check: (text) =>
                          normalizeRecipeIngredients(_lines(text)) == null
                          ? strings.invalidIngredients
                          : null,
                    ),
                    _textField(
                      'steps',
                      _steps,
                      label: strings.stepsField,
                      hint: strings.stepsHint,
                      isLong: true,
                      check: (text) =>
                          normalizeRecipeSteps(_lines(text)) == null
                          ? strings.invalidSteps
                          : null,
                    ),
                    if (error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          strings.explain(error),
                          key: const ValueKey('tavern_recipes_error'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          recipeControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          recipeControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemField(RecipesStrings strings) {
    final items = widget.book.items;
    final old = widget.recipe?.itemId;
    return recipeControl(
      'item_field',
      (key) => DropdownButtonFormField<String?>(
        key: key,
        initialValue: _itemId,
        isExpanded: true,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: strings.menuItem,
        ),
        items: [
          DropdownMenuItem(child: Text(strings.notOnMenu, overflow: .ellipsis)),
          // Saving must not lose it, because an import can bring it back.
          if (old != null && items.every((item) => item.id != old))
            DropdownMenuItem(
              value: old,
              child: Text(strings.goneFromMenu, overflow: .ellipsis),
            ),
          for (final item in items)
            DropdownMenuItem(
              value: item.id,
              child: Text(
                item.name.resolve(strings.language),
                overflow: .ellipsis,
              ),
            ),
        ],
        onChanged: _pickItem,
      ),
    );
  }

  Widget _textField(
    String id,
    TextEditingController controller, {
    required String label,
    required String? Function(String text) check,
    String? hint,
    bool isLong = false,
  }) => recipeControl(
    '${id}_field',
    (key) => TextFormField(
      key: key,
      controller: controller,
      minLines: isLong ? 4 : 1,
      maxLines: isLong ? 12 : 1,
      keyboardType: isLong ? .multiline : null,
      textCapitalization: .sentences,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        helperText: hint,
        helperMaxLines: 2,
        errorMaxLines: 3,
        alignLabelWithHint: true,
      ),
      validator: (text) => check(text ?? ''),
    ),
  );
}

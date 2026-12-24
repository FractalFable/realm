import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum RecipesStrings {
  en(
    title: 'Recipes',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    search: 'Search by name or ingredient',
    clearSearch: 'Clear the search',
    noMatch: 'No recipe has this.',
    empty: 'There are no recipes yet.',
    noneForItem: 'There is no recipe for this any more.',
    emptyAdmin: 'There are no recipes yet. Add the first one, so that everyone makes it the same way.',
    actions: 'Change',
    add: 'Add recipe',
    edit: 'Edit',
    delete: 'Delete',
    deleteQuestion:
        'Nobody can read it any more after this. The menu stays as it is.',
    makes: 'Makes',
    onMenu: 'On the menu',
    allergens: 'Allergens on the menu',
    noAllergens: 'none',
    ingredients: 'Ingredients',
    steps: 'Steps',
    name: 'Name',
    menuItem: 'What it makes',
    notOnMenu: 'Nothing on the menu',
    goneFromMenu: 'Something that is no longer on the menu',
    makesField: 'How much it makes (optional)',
    makesExample: 'Such as 4 portions',
    ingredientsHint: 'One on each line, such as 200 g flour',
    stepsField: 'Steps (optional)',
    stepsHint: 'One on each line',
    save: 'Save',
    cancel: 'Cancel',
    close: 'Close',
    invalidName: 'Enter up to $maxRecipeNameLength characters.',
    invalidMakes: 'Enter up to $maxRecipeYieldLength characters.',
    invalidIngredients:
        'Enter 1 to $maxRecipeIngredients lines of up to $maxRecipeIngredientLength characters.',
    invalidSteps:
        'Enter up to $maxRecipeSteps lines of up to $maxRecipeStepLength characters.',
    taken: 'There is already a recipe with this name.',
    gone: 'Someone else has deleted this recipe.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Recepti',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    search: 'Iščite po imenu ali sestavini',
    clearSearch: 'Počisti iskanje',
    noMatch: 'Tega nima noben recept.',
    empty: 'Receptov še ni.',
    noneForItem: 'Za to ni več recepta.',
    emptyAdmin:
        'Receptov še ni. Dodajte prvega, da bodo vsi pripravljali enako.',
    actions: 'Spremeni',
    add: 'Dodaj recept',
    edit: 'Uredi',
    delete: 'Izbriši',
    deleteQuestion:
        'Potem ga ne bo mogel prebrati nihče več. Meni ostane, kakršen je.',
    makes: 'Količina',
    onMenu: 'Na meniju',
    allergens: 'Alergeni na meniju',
    noAllergens: 'brez',
    ingredients: 'Sestavine',
    steps: 'Postopek',
    name: 'Ime',
    menuItem: 'Kaj nastane',
    notOnMenu: 'Nič z menija',
    goneFromMenu: 'Nekaj, česar ni več na meniju',
    makesField: 'Koliko nastane (neobvezno)',
    makesExample: 'Na primer 4 porcije',
    ingredientsHint: 'Vsaka v svoji vrstici, na primer 200 g moke',
    stepsField: 'Postopek (neobvezno)',
    stepsHint: 'Vsak korak v svoji vrstici',
    save: 'Shrani',
    cancel: 'Prekliči',
    close: 'Zapri',
    invalidName: 'Vnesite največ $maxRecipeNameLength znakov.',
    invalidMakes: 'Vnesite največ $maxRecipeYieldLength znakov.',
    invalidIngredients:
        'Število vrstic naj bo od 1 do $maxRecipeIngredients, v vsaki največ $maxRecipeIngredientLength znakov.',
    invalidSteps:
        'Vrstic naj bo največ $maxRecipeSteps, v vsaki največ $maxRecipeStepLength znakov.',
    taken: 'Recept s tem imenom že obstaja.',
    gone: 'Ta recept je nekdo že izbrisal.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const RecipesStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.search,
    required this.clearSearch,
    required this.noMatch,
    required this.empty,
    required this.noneForItem,
    required this.emptyAdmin,
    required this.actions,
    required this.add,
    required this.edit,
    required this.delete,
    required this.deleteQuestion,
    required this.makes,
    required this.onMenu,
    required this.allergens,
    required this.noAllergens,
    required this.ingredients,
    required this.steps,
    required this.name,
    required this.menuItem,
    required this.notOnMenu,
    required this.goneFromMenu,
    required this.makesField,
    required this.makesExample,
    required this.ingredientsHint,
    required this.stepsField,
    required this.stepsHint,
    required this.save,
    required this.cancel,
    required this.close,
    required this.invalidName,
    required this.invalidMakes,
    required this.invalidIngredients,
    required this.invalidSteps,
    required this.taken,
    required this.gone,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String search;
  final String clearSearch;
  final String noMatch;
  final String empty;
  final String noneForItem;
  final String emptyAdmin;
  final String actions;
  final String add;
  final String edit;
  final String delete;
  final String deleteQuestion;
  final String makes;
  final String onMenu;
  final String allergens;
  final String noAllergens;
  final String ingredients;
  final String steps;
  final String name;
  final String menuItem;
  final String notOnMenu;
  final String goneFromMenu;
  final String makesField;
  final String makesExample;
  final String ingredientsHint;
  final String stepsField;
  final String stepsHint;
  final String save;
  final String cancel;
  final String close;
  final String invalidName;
  final String invalidMakes;
  final String invalidIngredients;
  final String invalidSteps;
  final String taken;
  final String gone;
  final String unreachable;
  final String failed;

  /// The language of these texts, such as `en`. Here `name` is a label.
  String get language => EnumName(this).name;

  /// The texts in the language of the device, or in English.
  static RecipesStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict => taken,
    .notFound => gone,
    _ => failed,
  };
}

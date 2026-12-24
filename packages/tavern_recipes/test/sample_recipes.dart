import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_recipes/tavern_recipes.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');
final forbidden = ApiError(code: .forbidden, message: 'No.');

MenuItemDto _item(String id, Map<String, String> name, Set<Allergen> has) =>
    MenuItemDto(
      id: id,
      name: LocalizedText(name),
      price: Money(minorUnits: 450, currencyCode: 'EUR'),
      allergens: has,
    );

final sampleMenu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'food',
      name: LocalizedText(const {'en': 'Food'}),
      items: [
        _item(
          'soup',
          const {'en': 'Soup of the day', 'sl': 'Dnevna juha'},
          const {.milk, .gluten},
        ),
        _item('salad', const {'en': 'Green salad'}, const {}),
      ],
    ),
  ],
);

RecipeDto recipe(
  String id,
  String name, {
  String? itemId,
  String? makes,
  List<String> ingredients = const ['1 onion'],
  List<String> steps = const [],
}) => RecipeDto(
  id: id,
  name: name,
  itemId: itemId,
  makes: makes,
  ingredients: ingredients,
  steps: steps,
);

FakeRecipeRepository sampleRepository() => FakeRecipeRepository(
  menu: sampleMenu,
  recipes: [
    recipe('dough', 'Dough', ingredients: const ['200 g flour', '2 eggs']),
    recipe('old', 'Štruklji', itemId: 'gone'),
    recipe(
      'tomato',
      'Tomato soup',
      itemId: 'soup',
      makes: '4 portions',
      ingredients: const ['1 kg tomatoes', '1 onion'],
      steps: const ['Chop the onion.', 'Boil for 20 minutes.'],
    ),
  ],
);

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

MenuItemDto _item(
  String id,
  String en,
  String sl, {
  Set<Allergen> allergens = const {},
  bool isAvailable = true,
}) => MenuItemDto(
  id: id,
  name: LocalizedText({'en': en, 'sl': sl}),
  price: Money(minorUnits: 380, currencyCode: 'EUR'),
  allergens: allergens,
  isAvailable: isAvailable,
);

final sampleMenu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText(const {'en': 'Drinks', 'sl': 'Pijače'}),
      items: [
        _item('lager', 'Lager', 'Pivo', allergens: const {Allergen.gluten}),
        _item('lemonade', 'Lemonade', 'Limonada', isAvailable: false),
      ],
    ),
    MenuCategoryDto(
      id: 'kitchen',
      name: LocalizedText(const {'en': 'Kitchen', 'sl': 'Kuhinja'}),
      items: [
        _item(
          'toastie',
          'Toastie',
          'Toast',
          allergens: const {Allergen.milk, Allergen.gluten},
        ),
      ],
    ),
  ],
);

MenuOptionDto _option(
  String en,
  int cents, [
  Set<Allergen> allergens = const {},
]) => MenuOptionDto(
  id: en,
  name: LocalizedText({'en': en}),
  price: Money(minorUnits: cents, currencyCode: 'EUR'),
  allergens: allergens,
);

/// A coffee that needs one of two kinds of milk, and can have nuts.
final coffeeMenu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText(const {'en': 'Drinks'}),
      items: [
        _item(
          'coffee',
          'Coffee',
          'Kava',
        ).copyWith(optionGroupIds: const ['milk', 'extras']),
      ],
    ),
  ],
  optionGroups: [
    OptionGroupDto(
      id: 'milk',
      name: LocalizedText(const {'en': 'Milk'}),
      min: 1,
      max: 1,
      options: [
        _option('Cow', 0, const {.milk}),
        _option('Oat', 40, const {.gluten}),
      ],
    ),
    OptionGroupDto(
      id: 'extras',
      name: LocalizedText(const {'en': 'Extras'}),
      min: 0,
      max: 1,
      options: [
        _option('Nuts', 50, const {.nuts}),
      ],
    ),
  ],
);

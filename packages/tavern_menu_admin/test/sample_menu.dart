import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final lager = MenuItemDto(
  id: 'lager',
  name: LocalizedText(const {
    'en': 'House lager',
    'sl': 'Hišno pivo',
    'de': 'Hausbier',
    'fr': 'Bière maison',
  }),
  description: LocalizedText(const {'en': 'Crisp'}),
  price: Money(minorUnits: 380, currencyCode: 'EUR'),
  allergens: const {.gluten},
);

final lemonade = MenuItemDto(
  id: 'lemonade',
  name: LocalizedText(const {'en': 'Lemonade'}),
  price: Money(minorUnits: 290, currencyCode: 'EUR'),
  isAvailable: false,
);

final sampleMenu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText(const {'en': 'Drinks', 'sl': 'Pijače'}),
      items: [lager, lemonade],
    ),
    MenuCategoryDto(
      id: 'food',
      name: LocalizedText(const {'en': 'Food'}),
      items: const [],
    ),
  ],
);

final cow = MenuOptionDto(
  id: 'cow',
  name: LocalizedText(const {'en': "Cow's milk", 'fr': 'Lait'}),
  price: Money(minorUnits: 0, currencyCode: 'EUR'),
  allergens: const {.milk},
);

final oat = MenuOptionDto(
  id: 'oat',
  name: LocalizedText(const {'en': 'Oat milk'}),
  price: Money(minorUnits: 50, currencyCode: 'EUR'),
);

/// The [sampleMenu], where guests choose a milk for the [lager].
final milkMenu = MenuDto(
  categories: [
    sampleMenu.categories.first.copyWith(
      items: [
        lager.copyWith(optionGroupIds: const ['milk']),
        lemonade,
      ],
    ),
    sampleMenu.categories.last,
  ],
  optionGroups: [
    OptionGroupDto(
      id: 'milk',
      name: LocalizedText(const {'en': 'Milk'}),
      min: 1,
      max: 1,
      options: [cow, oat],
    ),
  ],
);

final offline = ApiError(code: .networkError, message: 'Offline.');

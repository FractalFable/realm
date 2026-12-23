import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final lager = MenuItemDto(
  id: 'lager',
  name: LocalizedText(const {
    'en': 'House lager',
    'sl': 'Hišno pivo',
    'de': 'Hausbier',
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

final offline = ApiError(code: .networkError, message: 'Offline.');

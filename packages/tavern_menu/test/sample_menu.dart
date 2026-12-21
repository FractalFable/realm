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

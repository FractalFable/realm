import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');
final menuChanged = ApiError(
  code: .conflict,
  message: 'The prices have changed.',
  fieldErrors: const {'items': 'price'},
);

Money eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

LocalizedText text(String en, [String? sl]) =>
    LocalizedText({'en': en, 'sl': ?sl});

MenuItemDto item(
  String name,
  int price, {
  String? sl,
  bool isAvailable = true,
  List<String> groups = const [],
}) => MenuItemDto(
  id: name.toLowerCase(),
  name: text(name, sl),
  price: eur(price),
  allergens: const {Allergen.gluten},
  isAvailable: isAvailable,
  optionGroupIds: groups,
);

final lager = item('Lager', 380, sl: 'Svetlo pivo');
final soup = item('Soup', 450, sl: 'Juha');
final coffee = item('Coffee', 200, groups: ['milk']);
final cider = item('Cider', 400, isAvailable: false);

final milk = OptionGroupDto(
  id: 'milk',
  name: text('Milk'),
  min: 1,
  max: 1,
  options: [
    MenuOptionDto(id: 'cow', name: text('Cow'), price: eur(0)),
    MenuOptionDto(id: 'oat', name: text('Oat'), price: eur(40)),
  ],
);

MenuDto menuOf(List<MenuItemDto> drinks, [List<MenuItemDto> food = const []]) =>
    MenuDto(
      categories: [
        MenuCategoryDto(id: 'drinks', name: text('Drinks'), items: drinks),
        MenuCategoryDto(id: 'food', name: text('Food'), items: food),
      ],
      optionGroups: [milk],
    );

final sampleMenu = menuOf([lager, coffee, cider], [soup]);

final tables = [
  for (final (name, zone) in [('1', null), ('12', 'Terrace')])
    BillTableDto(
      id: 't$name',
      table: GuestTableDto(name: name, zone: zone),
    ),
];

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

MenuItemDto sampleItem(String id, int cents, {String? sl}) => MenuItemDto(
  id: id,
  name: LocalizedText({'en': id, 'sl': ?sl}),
  price: Money(minorUnits: cents, currencyCode: 'EUR'),
);

final lager = sampleItem('Lager', 380, sl: 'Pivo');
final soup = sampleItem('Soup', 450, sl: 'Juha');

MenuOptionDto _option(
  String id,
  int cents, {
  bool isAvailable = true,
  Set<Allergen> allergens = const {},
}) => MenuOptionDto(
  id: id,
  name: LocalizedText({'en': id}),
  price: Money(minorUnits: cents, currencyCode: 'EUR'),
  allergens: allergens,
  isAvailable: isAvailable,
);

final cow = _option('Cow', 0, allergens: const {.milk});
final oat = _option('Oat', 40, allergens: const {.gluten});
final shot = _option('Shot', 80);
final syrup = _option('Syrup', 50);
final cream = _option('Cream', 30);

/// One of these has to be picked.
final milk = OptionGroupDto(
  id: 'milk',
  name: LocalizedText(const {'en': 'Milk'}),
  min: 1,
  max: 1,
  options: [cow, oat, _option('Soy', 40, isAvailable: false)],
);

/// Up to two of these.
final extras = OptionGroupDto(
  id: 'extras',
  name: LocalizedText(const {'en': 'Extras'}),
  min: 0,
  max: 2,
  options: [shot, syrup, cream],
);
final coffee = sampleItem(
  'Coffee',
  200,
).copyWith(optionGroupIds: const ['milk', 'extras']);

MenuDto sampleMenu(
  List<MenuItemDto> items, {
  List<OptionGroupDto> groups = const [],
}) => MenuDto(
  optionGroups: groups,
  categories: [
    MenuCategoryDto(
      id: 'all',
      name: LocalizedText(const {'en': 'All'}),
      items: items,
    ),
  ],
);

final code = TableCode(value: 'code-of-the-table');
final offline = ApiError(code: .networkError, message: 'Offline.');
final menuChanged = ApiError(code: .conflict, message: 'Changed.');

/// A bill of 3.80 with [due] cents left to pay, or more if that is more.
GuestBillDto bill(int due, [OnlinePaymentStatus? payment]) => GuestBillDto(
  total: Money(minorUnits: due > 380 ? due : 380, currencyCode: 'EUR'),
  due: Money(minorUnits: due, currencyCode: 'EUR'),
  onlinePayment: payment,
);

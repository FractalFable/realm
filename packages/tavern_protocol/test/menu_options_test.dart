import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

MenuOptionDto _option(
  String id, {
  int cents = 0,
  bool isAvailable = true,
  Set<Allergen> allergens = const {},
}) => MenuOptionDto(
  id: id,
  name: LocalizedText({'en': id}),
  price: _eur(cents),
  allergens: allergens,
  isAvailable: isAvailable,
);

OptionGroupDto _group(
  String id,
  List<MenuOptionDto> options, {
  int min = 0,
  int max = 1,
}) => OptionGroupDto(
  id: id,
  name: LocalizedText({'en': id}),
  min: min,
  max: max,
  options: options,
);

final _milk = _group('milk', [
  _option('cow', allergens: const {.milk}),
  _option('oat', cents: 40, allergens: const {.gluten}),
  _option('soy', isAvailable: false),
], min: 1);
final _extras = _group('extras', [
  _option('shot', cents: 80),
  _option('syrup', cents: 50),
], max: 2);

MenuDto _menu({
  List<String> groupIds = const ['extras', 'milk'],
  List<OptionGroupDto>? groups,
}) => MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText({'en': 'Drinks'}),
      items: [
        MenuItemDto(
          id: 'coffee',
          name: LocalizedText({'en': 'Coffee'}),
          price: _eur(200),
          optionGroupIds: groupIds,
        ),
      ],
    ),
  ],
  optionGroups: groups ?? [_milk, _extras],
);

Map<String, Object?> _roundTrip(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('a menu with options survives a JSON round trip', () {
    final menu = _menu();
    final decoded = MenuDto.fromJson(_roundTrip(menu.toJson()));
    expect(decoded, menu);
    expect(decoded.hashCode, menu.hashCode);
    expect(decoded, isNot(_menu(groupIds: const ['milk'])));
    expect(decoded, isNot(menu.copyWith(optionGroups: [_extras, _milk])));
    final item = decoded.categories.single.items.single;
    expect(decoded.groupsOf(item), [_extras, _milk]);
  });

  test('a menu from before there were options has none', () {
    final menu = _menu(groupIds: const [], groups: const []);
    final json = _roundTrip(menu.toJson())..remove('optionGroups');
    expect(MenuDto.fromJson(json), menu);
    expect(_menu().withoutOptions(), menu);
  });

  test('refuses a menu whose options do not fit together', () {
    for (final (what, build) in [
      ('unknown group', () => _menu(groupIds: const ['size'])),
      ('group named twice', () => _menu(groupIds: const ['milk', 'milk'])),
      ('two groups with one id', () => _menu(groups: [_milk, _milk, _extras])),
      (
        'an option in two groups',
        () => _menu(
          groups: [
            _milk,
            _group('extras', [_option('oat')]),
          ],
        ),
      ),
      ('nothing to pick', () => _group('a', const [])),
      ('more picks than options', () => _group('a', [_option('b')], max: 2)),
      ('blank id', () => _option(' ')),
      ('discount', () => _option('a', cents: -1)),
    ]) {
      expect(build, throwsArgumentError, reason: what);
    }
    final dollars = MenuOptionDto(
      id: 'big',
      name: LocalizedText({'en': 'Big'}),
      price: Money(minorUnits: 1, currencyCode: 'USD'),
    );
    expect(
      () => _menu(
        groupIds: const [],
        groups: [
          _group('size', [dollars]),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('picks options as the groups allow it, in menu order', () {
    List<String>? pick(Set<String> ids) =>
        pickOptions([_milk, _extras], ids)?.map((o) => o.id).toList();
    expect(pick({'cow'}), ['cow']);
    expect(pick({'syrup', 'shot', 'oat'}), ['oat', 'shot', 'syrup']);
    expect(pick({}), isNull, reason: 'the milk is missing');
    expect(pick({'shot'}), isNull, reason: 'the milk is missing');
    expect(pick({'cow', 'oat'}), isNull, reason: 'two kinds of milk');
    expect(pick({'soy'}), isNull, reason: 'sold out');
    expect(pick({'cow', 'cheese'}), isNull, reason: 'no such option');
    expect(pickOptions(const [], const {}), isEmpty);
    expect(pickOptions(const [], const {'cow'}), isNull);
  });

  test('an item is sold out with everything that guests must choose from', () {
    MenuDto soldOut(OptionGroupDto group) => _menu(
      groups: [
        for (final other in [_milk, _extras])
          if (other.id != group.id)
            other
          else
            other.withOptions([
              for (final option in other.options)
                option.withAvailability(isAvailable: false),
            ]),
      ],
    );
    bool canOrder(MenuDto menu) =>
        menu.canOrder(menu.categories.single.items.single);
    expect(canOrder(_menu()), isTrue);
    expect(canOrder(soldOut(_extras)), isTrue);
    expect(canOrder(soldOut(_milk)), isFalse);
  });
}

import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

MenuItemDto _item(String id, {int price = 350, String currency = 'EUR'}) =>
    MenuItemDto(
      id: id,
      name: LocalizedText({'en': 'Example $id', 'sl': 'Primer $id'}),
      price: Money(minorUnits: price, currencyCode: currency),
      allergens: const {Allergen.milk, Allergen.gluten},
    );

MenuDto _menu(List<MenuItemDto> items) => MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText({'en': 'Drinks'}),
      items: items,
    ),
  ],
);

Map<String, Object?> _roundTrip(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('survives a JSON round trip', () {
    final menu = _menu([
      _item('a').copyWith(description: LocalizedText({'en': 'Tasty'})),
      _item('b').copyWith(isAvailable: false),
    ]);
    final decoded = MenuDto.fromJson(_roundTrip(menu.toJson()));
    expect(decoded, menu);
    expect(decoded.hashCode, menu.hashCode);
    expect(decoded.categories.single.items.first.description, isNotNull);
  });

  test('without a station, a category belongs to the bar', () {
    final category = _menu([_item('a')]).categories.single;
    final kitchen = category.copyWith(station: .kitchen);
    expect(kitchen, isNot(category));
    final json = _roundTrip(kitchen.toJson());
    expect(MenuCategoryDto.fromJson(json), kitchen);
    expect(MenuCategoryDto.fromJson({...json}..remove('station')), category);
    expect(
      () => MenuCategoryDto.fromJson({...json, 'station': 'cellar'}),
      throwsArgumentError,
    );
  });

  test('writes allergens in legal order, whatever the set order', () {
    expect(_item('a').toJson()['allergens'], ['gluten', 'milk']);
  });

  test('rejects duplicate ids, mixed currencies, and bad items', () {
    expect(() => _menu([_item('a'), _item('a')]), throwsArgumentError);
    expect(
      () => _menu([_item('a'), _item('b', currency: 'USD')]),
      throwsArgumentError,
    );
    expect(() => _item(' '), throwsArgumentError);
    expect(() => _item('a', price: -1), throwsArgumentError);
    final category = _menu([_item('a')]).categories.single;
    expect(
      () => MenuDto(
        categories: [
          category,
          category.copyWith(items: const []),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('names the field when the wire data is wrong', () {
    final good = _item('a').toJson();
    for (final (key, bad) in [
      ('id', 7),
      ('name', 'text'),
      ('description', 'text'),
      ('price', 3.5),
      ('allergens', 'milk'),
      ('allergens', [1]),
      ('allergens', ['kiwi']),
      ('isAvailable', null),
    ]) {
      expect(
        () => MenuItemDto.fromJson(_roundTrip({...good, key: bad})),
        throwsArgumentError,
        reason: '$key = $bad',
      );
    }
  });

  test('cannot be changed after it is created', () {
    final item = _item('a');
    expect(() => item.allergens.add(Allergen.fish), throwsUnsupportedError);
    expect(() => _menu([item]).categories.clear(), throwsUnsupportedError);
  });

  test('getMenu is public', () {
    expect(getMenu.path, '/api/v1/menu');
    expect(getMenu.requiresAuth, isFalse);
  });
}

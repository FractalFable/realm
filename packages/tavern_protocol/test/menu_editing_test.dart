import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _roundTrip(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

final _item = SaveMenuItemRequest(
  id: 'lager',
  categoryId: 'drinks',
  name: LocalizedText({'en': 'Lager'}),
  description: LocalizedText({'en': 'Cold'}),
  price: Money(minorUnits: 380, currencyCode: 'EUR'),
  allergens: const {.milk, .gluten},
);

void main() {
  test('an item survives a JSON round trip', () {
    final json = _roundTrip(_item.toJson());
    final decoded = SaveMenuItemRequest.fromJson(json);
    expect(decoded.toJson(), _item.toJson());
    expect(json['allergens'], ['gluten', 'milk']);
    final added = SaveMenuItemRequest.fromJson(
      json
        ..remove('id')
        ..remove('description'),
    );
    expect(added.id, isNull);
    expect(added.description, isNull);
  });

  test('an item without a word on allergens is refused', () {
    for (final key in ['categoryId', 'name', 'price', 'allergens']) {
      expect(
        () => SaveMenuItemRequest.fromJson(
          _roundTrip(_item.toJson())..remove(key),
        ),
        throwsArgumentError,
        reason: key,
      );
    }
  });

  test('the small requests survive a JSON round trip', () {
    const availability = SetAvailabilityRequest('a', isAvailable: false);
    const move = MoveMenuEntryRequest('a', isUp: true);
    final category = SaveMenuCategoryRequest(
      id: null,
      name: LocalizedText({'sl': 'Pijače'}),
    );
    final moved = SaveMenuCategoryRequest(
      id: 'food',
      name: LocalizedText({'en': 'Food'}),
      station: .kitchen,
    );
    for (final (sent, received) in [
      (
        availability.toJson(),
        SetAvailabilityRequest.fromJson(_roundTrip(availability.toJson()))
            .toJson(),
      ),
      (
        move.toJson(),
        MoveMenuEntryRequest.fromJson(_roundTrip(move.toJson())).toJson(),
      ),
      (
        category.toJson(),
        SaveMenuCategoryRequest.fromJson(_roundTrip(category.toJson()))
            .toJson(),
      ),
      (
        moved.toJson(),
        SaveMenuCategoryRequest.fromJson(_roundTrip(moved.toJson())).toJson(),
      ),
      (
        const MenuEntryIdRequest('a').toJson(),
        MenuEntryIdRequest.fromJson(const {'id': 'a'}).toJson(),
      ),
    ]) {
      expect(received, sent);
    }
    expect(
      () => SetAvailabilityRequest.fromJson(const {'id': 'a'}),
      throwsArgumentError,
    );
  });

  test('what guests can choose survives a JSON round trip', () {
    expect(_item.toJson(), isNot(contains('optionGroupIds')));
    for (final ids in [
      <String>[],
      ['size', 'milk'],
    ]) {
      final item = SaveMenuItemRequest(
        id: null,
        categoryId: 'drinks',
        name: _item.name,
        description: null,
        price: _item.price,
        allergens: const {},
        optionGroupIds: ids,
      );
      final decoded = SaveMenuItemRequest.fromJson(_roundTrip(item.toJson()));
      expect(decoded.optionGroupIds, ids);
    }
    final group = SaveOptionGroupRequest(
      id: 'milk',
      name: LocalizedText({'en': 'Milk'}),
      min: 1,
      max: 1,
      options: [
        for (final id in ['oat', null])
          SaveMenuOption(
            id: id,
            name: LocalizedText({'en': 'Oat'}),
            price: Money(minorUnits: 40, currencyCode: 'EUR'),
            allergens: const {.gluten},
          ),
      ],
    );
    final json = _roundTrip(group.toJson());
    expect(SaveOptionGroupRequest.fromJson(json).toJson(), group.toJson());
    expect(
      () => SaveMenuOption.fromJson(
        _roundTrip(group.options.first.toJson())..remove('allergens'),
      ),
      throwsArgumentError,
    );
  });

  test('every endpoint that changes the menu needs a session', () {
    for (final endpoint in [
      setMenuItemAvailability,
      ...[saveMenuItem, moveMenuItem, deleteMenuItem],
      ...[setMenuOptionAvailability, saveOptionGroup, deleteOptionGroup],
      ...[saveMenuCategory, moveMenuCategory, deleteMenuCategory],
    ]) {
      expect(endpoint.requiresAuth, isTrue, reason: endpoint.path);
    }
  });
}

import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// One product a guest can order.
@immutable
class const MenuItemDto._({
  required final String id,
  required final LocalizedText name,
  required final LocalizedText? description,
  required final Money price,
  required final Set<Allergen> allergens,
  required final bool isAvailable,
}) {
  /// Creates a validated [MenuItemDto].
  factory MenuItemDto({
    required String id,
    required LocalizedText name,
    required Money price,
    LocalizedText? description,
    Set<Allergen> allergens = const {},
    bool isAvailable = true,
  }) {
    if (price.minorUnits < 0) {
      throw ArgumentError.value(price, 'price', 'Must not be negative.');
    }
    return MenuItemDto._(
      id: _requireId(id),
      name: name,
      description: description,
      price: price,
      allergens: Set.unmodifiable(allergens),
      isAvailable: isAvailable,
    );
  }

  /// Decodes and validates a [MenuItemDto] from JSON.
  factory MenuItemDto.fromJson(Map<String, Object?> json) => MenuItemDto(
    id: field(json, 'id'),
    name: LocalizedText.fromJson(field(json, 'name')),
    description: switch (field<Map<String, Object?>?>(json, 'description')) {
      null => null,
      final text => LocalizedText.fromJson(text),
    },
    price: Money.fromJson(field(json, 'price')),
    allergens: listField(json, 'allergens', Allergen.fromName).toSet(),
    isAvailable: field(json, 'isAvailable'),
  );

  /// Serializes this item to JSON, with allergens in legal order.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name.toJson(),
    'description': ?description?.toJson(),
    'price': price.toJson(),
    'allergens': [
      for (final allergen in Allergen.values)
        if (allergens.contains(allergen)) allergen.name,
    ],
    'isAvailable': isAvailable,
  };

  /// Returns a copy with the given fields replaced.
  MenuItemDto copyWith({
    String? id,
    LocalizedText? name,
    LocalizedText? description,
    Money? price,
    Set<Allergen>? allergens,
    bool? isAvailable,
  }) => MenuItemDto(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    price: price ?? this.price,
    allergens: allergens ?? this.allergens,
    isAvailable: isAvailable ?? this.isAvailable,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuItemDto &&
          other.id == id &&
          other.name == name &&
          other.description == description &&
          other.price == price &&
          other.allergens.length == allergens.length &&
          other.allergens.containsAll(allergens) &&
          other.isAvailable == isAvailable;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    price,
    Object.hashAllUnordered(allergens),
    isAvailable,
  );

  @override
  String toString() => 'MenuItemDto($id, $price, available: $isAvailable)';
}

/// A titled group of items, in display order.
@immutable
class const MenuCategoryDto._({
  required final String id,
  required final LocalizedText name,

  /// Who makes the items in it.
  required final PrepStation station,
  required final List<MenuItemDto> items,
}) {
  /// Creates a validated [MenuCategoryDto].
  factory MenuCategoryDto({
    required String id,
    required LocalizedText name,
    required List<MenuItemDto> items,
    PrepStation station = .bar,
  }) => MenuCategoryDto._(
    id: _requireId(id),
    name: name,
    station: station,
    items: List.unmodifiable(items),
  );

  /// Decodes and validates a [MenuCategoryDto] from JSON. Without a station,
  /// such as in a menu file from before there were any, it is the bar's.
  factory MenuCategoryDto.fromJson(Map<String, Object?> json) =>
      MenuCategoryDto(
        id: field(json, 'id'),
        name: LocalizedText.fromJson(field(json, 'name')),
        station: stationField(json) ?? .bar,
        items: listField(json, 'items', MenuItemDto.fromJson),
      );

  /// Serializes this category to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name.toJson(),
    'station': station.name,
    'items': [for (final item in items) item.toJson()],
  };

  /// Returns a copy with the given fields replaced.
  MenuCategoryDto copyWith({
    String? id,
    LocalizedText? name,
    PrepStation? station,
    List<MenuItemDto>? items,
  }) => MenuCategoryDto(
    id: id ?? this.id,
    name: name ?? this.name,
    station: station ?? this.station,
    items: items ?? this.items,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuCategoryDto &&
          other.id == id &&
          other.name == name &&
          other.station == station &&
          listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(id, name, station, Object.hashAll(items));

  @override
  String toString() => 'MenuCategoryDto($id, ${items.length} items)';
}

/// The whole guest menu. Ids are unique and all prices share one currency.
@immutable
class const MenuDto._({required final List<MenuCategoryDto> categories}) {
  /// Creates a validated [MenuDto].
  factory MenuDto({required List<MenuCategoryDto> categories}) {
    final categoryIds = <String>{};
    final itemIds = <String>{};
    final currencies = <String>{};
    for (final category in categories) {
      if (!categoryIds.add(category.id)) {
        throw ArgumentError.value(category.id, 'categories', 'Duplicate id.');
      }
      for (final item in category.items) {
        if (!itemIds.add(item.id)) {
          throw ArgumentError.value(item.id, 'items', 'Duplicate id.');
        }
        currencies.add(item.price.currencyCode);
      }
    }
    if (currencies.length > 1) {
      throw ArgumentError.value(currencies, 'price', 'Mixed currencies.');
    }
    return MenuDto._(categories: List.unmodifiable(categories));
  }

  /// Decodes and validates a [MenuDto] from JSON.
  factory MenuDto.fromJson(Map<String, Object?> json) => MenuDto(
    categories: listField(json, 'categories', MenuCategoryDto.fromJson),
  );

  /// Serializes this menu to JSON.
  Map<String, Object?> toJson() => {
    'categories': [for (final category in categories) category.toJson()],
  };

  /// Returns a copy with the given fields replaced.
  MenuDto copyWith({List<MenuCategoryDto>? categories}) =>
      MenuDto(categories: categories ?? this.categories);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuDto && listEquals(other.categories, categories);

  @override
  int get hashCode => Object.hashAll(categories);

  @override
  String toString() => 'MenuDto(${categories.length} categories)';
}

String _requireId(String id) => id.trim().isEmpty
    ? throw ArgumentError.value(id, 'id', 'Must not be empty.')
    : id;

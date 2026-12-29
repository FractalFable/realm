import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'happy_hours.dart';
import 'json_fields.dart';
import 'menu_options.dart';
import 'weekly_hours.dart';

/// One product a guest can order.
@immutable
class const MenuItemDto._({
  required final String id,
  required final LocalizedText name,
  required final LocalizedText? description,

  /// What it costs outside happy hours, before options.
  required final Money price,

  /// What it costs instead while a happy hour is on, or `null`. The server says
  /// so, and [currentPrice] is what guests pay.
  required final Money? priceNow,
  required final Set<Allergen> allergens,
  required final bool isAvailable,

  /// What guests can choose about it: the ids of groups in
  /// [MenuDto.optionGroups], in the order in which guests see them.
  required final List<String> optionGroupIds,
}) {
  /// Creates a validated [MenuItemDto].
  factory MenuItemDto({
    required String id,
    required LocalizedText name,
    required Money price,
    LocalizedText? description,
    Set<Allergen> allergens = const {},
    bool isAvailable = true,
    List<String> optionGroupIds = const [],
    Money? priceNow,
  }) {
    if (price.minorUnits < 0) {
      throw ArgumentError.value(price, 'price', 'Must not be negative.');
    }
    if (priceNow != null &&
        (priceNow.minorUnits < 0 ||
            priceNow.minorUnits >= price.minorUnits ||
            priceNow.currencyCode != price.currencyCode)) {
      throw ArgumentError.value(priceNow, 'priceNow', 'Must be a lower price.');
    }
    if (optionGroupIds.toSet().length != optionGroupIds.length) {
      throw ArgumentError('Name each group once.', 'optionGroupIds');
    }
    return MenuItemDto._(
      id: _requireId(id),
      name: name,
      description: description,
      price: price,
      priceNow: priceNow,
      allergens: Set.unmodifiable(allergens),
      isAvailable: isAvailable,
      optionGroupIds: List.unmodifiable(optionGroupIds),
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
    priceNow: switch (field<Map<String, Object?>?>(json, 'priceNow')) {
      null => null,
      final price => Money.fromJson(price),
    },
    allergens: listField(json, 'allergens', Allergen.fromName).toSet(),
    isAvailable: field(json, 'isAvailable'),
    optionGroupIds: listFieldOrEmpty(json, 'optionGroupIds', _same),
  );

  /// What it costs now, before options.
  Money get currentPrice => priceNow ?? price;

  /// Serializes this item to JSON, with allergens in legal order.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name.toJson(),
    'description': ?description?.toJson(),
    'price': price.toJson(),
    'priceNow': ?priceNow?.toJson(),
    'allergens': [
      for (final allergen in Allergen.values)
        if (allergens.contains(allergen)) allergen.name,
    ],
    'isAvailable': isAvailable,
    'optionGroupIds': optionGroupIds,
  };

  /// Returns a copy with the given fields replaced.
  MenuItemDto copyWith({
    String? id,
    LocalizedText? name,
    LocalizedText? description,
    Money? price,
    Set<Allergen>? allergens,
    bool? isAvailable,
    List<String>? optionGroupIds,
    Money? Function()? priceNow,
  }) => MenuItemDto(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    price: price ?? this.price,
    priceNow: priceNow == null ? this.priceNow : priceNow(),
    allergens: allergens ?? this.allergens,
    isAvailable: isAvailable ?? this.isAvailable,
    optionGroupIds: optionGroupIds ?? this.optionGroupIds,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuItemDto &&
          other.id == id &&
          other.name == name &&
          other.description == description &&
          other.price == price &&
          other.priceNow == priceNow &&
          other.allergens.length == allergens.length &&
          other.allergens.containsAll(allergens) &&
          other.isAvailable == isAvailable &&
          listEquals(other.optionGroupIds, optionGroupIds);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    price,
    priceNow,
    Object.hashAllUnordered(allergens),
    isAvailable,
    Object.hashAll(optionGroupIds),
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

  /// When guests can order what is in it, by the venue's clock. If empty, that
  /// is always.
  required final List<WeeklyHoursDto> hours,

  /// Whether it is within [hours] now. The server says so, because only it knows
  /// the venue's clock.
  required final bool isServedNow,
}) {
  /// Creates a validated [MenuCategoryDto].
  factory MenuCategoryDto({
    required String id,
    required LocalizedText name,
    required List<MenuItemDto> items,
    PrepStation station = .bar,
    List<WeeklyHoursDto> hours = const [],
    bool isServedNow = true,
  }) {
    if (hours.length > maxServingHours) {
      throw ArgumentError.value(
        hours.length,
        'hours',
        'Expected at most $maxServingHours.',
      );
    }
    return MenuCategoryDto._(
      id: _requireId(id),
      name: name,
      station: station,
      items: List.unmodifiable(items),
      hours: List.unmodifiable(hours),
      isServedNow: isServedNow,
    );
  }

  /// Decodes and validates a [MenuCategoryDto] from JSON. Without a station,
  /// such as in a menu file from before there were any, it is the bar's.
  factory MenuCategoryDto.fromJson(Map<String, Object?> json) =>
      MenuCategoryDto(
        id: field(json, 'id'),
        name: LocalizedText.fromJson(field(json, 'name')),
        station: stationField(json) ?? .bar,
        items: listField(json, 'items', MenuItemDto.fromJson),
        hours: listFieldOrEmpty(json, 'hours', WeeklyHoursDto.fromJson),
        isServedNow: field<bool?>(json, 'isServedNow') ?? true,
      );

  /// Serializes this category to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name.toJson(),
    'station': station.name,
    'items': [for (final item in items) item.toJson()],
    if (hours.isNotEmpty) 'hours': [for (final some in hours) some.toJson()],
    if (!isServedNow) 'isServedNow': false,
  };

  /// Returns a copy with the given fields replaced.
  MenuCategoryDto copyWith({
    String? id,
    LocalizedText? name,
    PrepStation? station,
    List<MenuItemDto>? items,
    List<WeeklyHoursDto>? hours,
    bool? isServedNow,
  }) => MenuCategoryDto(
    id: id ?? this.id,
    name: name ?? this.name,
    station: station ?? this.station,
    items: items ?? this.items,
    hours: hours ?? this.hours,
    isServedNow: isServedNow ?? this.isServedNow,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuCategoryDto &&
          other.id == id &&
          other.name == name &&
          other.station == station &&
          listEquals(other.items, items) &&
          listEquals(other.hours, hours) &&
          other.isServedNow == isServedNow;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    station,
    Object.hashAll(items),
    Object.hashAll(hours),
    isServedNow,
  );

  @override
  String toString() => 'MenuCategoryDto($id, ${items.length} items)';
}

/// The whole guest menu. Ids are unique and all prices share one currency.
@immutable
class const MenuDto._({
  required final List<MenuCategoryDto> categories,

  /// What guests can choose about the items that name them.
  required final List<OptionGroupDto> optionGroups,
}) {
  /// Creates a validated [MenuDto].
  factory MenuDto({
    required List<MenuCategoryDto> categories,
    List<OptionGroupDto> optionGroups = const [],
  }) {
    final groupIds = {for (final group in optionGroups) group.id};
    final options = optionGroups.expand((group) => group.options);
    if (groupIds.length != optionGroups.length ||
        {for (final option in options) option.id}.length != options.length) {
      throw ArgumentError('Duplicate id.', 'optionGroups');
    }
    final categoryIds = <String>{};
    final itemIds = <String>{};
    final currencies = {
      for (final option in options) option.price.currencyCode,
    };
    for (final category in categories) {
      if (!categoryIds.add(category.id)) {
        throw ArgumentError.value(category.id, 'categories', 'Duplicate id.');
      }
      for (final item in category.items) {
        if (!itemIds.add(item.id)) {
          throw ArgumentError.value(item.id, 'items', 'Duplicate id.');
        }
        if (!groupIds.containsAll(item.optionGroupIds)) {
          throw ArgumentError('No such group.', 'optionGroupIds');
        }
        currencies.add(item.price.currencyCode);
      }
    }
    if (currencies.length > 1) {
      throw ArgumentError.value(currencies, 'price', 'Mixed currencies.');
    }
    return MenuDto._(
      categories: List.unmodifiable(categories),
      optionGroups: List.unmodifiable(optionGroups),
    );
  }

  /// Decodes and validates a [MenuDto] from JSON.
  factory MenuDto.fromJson(Map<String, Object?> json) => MenuDto(
    categories: listField(json, 'categories', MenuCategoryDto.fromJson),
    optionGroups: listFieldOrEmpty(
      json,
      'optionGroups',
      OptionGroupDto.fromJson,
    ),
  );

  /// What every price is in, or `null` if there is none yet.
  String? get currencyCode => categories
      .expand((category) => category.items)
      .map((item) => item.price)
      .followedBy(
        optionGroups.expand((group) => group.options).map((o) => o.price),
      )
      .firstOrNull
      ?.currencyCode;

  /// What guests can choose about [item], in the order in which they see it.
  List<OptionGroupDto> groupsOf(MenuItemDto item) => [
    for (final id in item.optionGroupIds)
      ...optionGroups.where((group) => group.id == id),
  ];

  /// Whether guests can have [item]: it is served now and not sold out, and
  /// neither is everything that they would have to choose from. With [atAnyTime],
  /// as for staff, it does not have to be served now.
  bool canOrder(MenuItemDto item, {bool atAnyTime = false}) =>
      item.isAvailable &&
      (atAnyTime || isServedNow(item)) &&
      groupsOf(item).every((group) => group.isAnswerable);

  /// Whether the category of [item] is served now.
  bool isServedNow(MenuItemDto item) => !categories.any(
    (category) =>
        !category.isServedNow &&
        category.items.any((other) => other.id == item.id),
  );

  /// This menu while [happyHours] are on, and no others.
  MenuDto during(Iterable<HappyHourDto> happyHours) => MenuDto(
    categories: [
      for (final category in categories)
        category.copyWith(
          items: [
            for (final item in category.items)
              item.copyWith(
                priceNow: () => happyHours.priceNow(category.id, item.price),
              ),
          ],
        ),
    ],
    optionGroups: optionGroups,
  );

  /// This menu when the venue's own clock shows [local], as if that were UTC.
  /// Without a clock, everything is served.
  MenuDto servedAt(DateTime? local) => copyWith(
    categories: [
      for (final category in categories)
        category.copyWith(
          isServedNow: local == null || category.hours.areOnAt(local),
        ),
    ],
  );

  /// This menu for a venue that does not use options.
  MenuDto withoutOptions() => MenuDto(
    categories: [
      for (final category in categories)
        category.copyWith(
          items: [
            for (final item in category.items)
              item.copyWith(optionGroupIds: const []),
          ],
        ),
    ],
  );

  /// Serializes this menu to JSON.
  Map<String, Object?> toJson() => {
    'categories': [for (final category in categories) category.toJson()],
    'optionGroups': [for (final group in optionGroups) group.toJson()],
  };

  /// Returns a copy with the given fields replaced.
  MenuDto copyWith({
    List<MenuCategoryDto>? categories,
    List<OptionGroupDto>? optionGroups,
  }) => MenuDto(
    categories: categories ?? this.categories,
    optionGroups: optionGroups ?? this.optionGroups,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuDto &&
          listEquals(other.categories, categories) &&
          listEquals(other.optionGroups, optionGroups);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(categories), Object.hashAll(optionGroups));

  @override
  String toString() => 'MenuDto(${categories.length} categories)';
}

String _same(String id) => id;

String _requireId(String id) => id.trim().isEmpty
    ? throw ArgumentError.value(id, 'id', 'Must not be empty.')
    : id;

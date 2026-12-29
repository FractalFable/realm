import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'weekly_hours.dart';

/// Adds an item to the menu, or changes everything about one but whether it is
/// sold out. That has its own request, so that saving a form that was open for
/// a while never puts a sold-out item back on sale.
@immutable
class const SaveMenuItemRequest({
  /// The item to change, or `null` for a new one.
  required final String? id,

  /// Where it belongs. In another category than before, it goes to the end.
  required final String categoryId,
  required final LocalizedText name,
  required final LocalizedText? description,
  required final Money price,
  required final Set<Allergen> allergens,

  /// What guests can choose about it. With `null` that stays as it is.
  final List<String>? optionGroupIds,
}) {
  /// Decodes a [SaveMenuItemRequest] from JSON. The allergens have to be there,
  /// also if there are none, so that nobody forgets them.
  factory SaveMenuItemRequest.fromJson(Map<String, Object?> json) =>
      SaveMenuItemRequest(
        id: field(json, 'id'),
        categoryId: field(json, 'categoryId'),
        name: LocalizedText.fromJson(field(json, 'name')),
        description: switch (field<Map<String, Object?>?>(
          json,
          'description',
        )) {
          null => null,
          final text => LocalizedText.fromJson(text),
        },
        price: Money.fromJson(field(json, 'price')),
        allergens: listField(json, 'allergens', Allergen.fromName).toSet(),
        optionGroupIds: json['optionGroupIds'] == null
            ? null
            : listField<String, String>(json, 'optionGroupIds', (id) => id),
      );

  /// Copies this request so that it leaves the item's options as they are.
  SaveMenuItemRequest withoutOptionGroups() => SaveMenuItemRequest(
    id: id,
    categoryId: categoryId,
    name: name,
    description: description,
    price: price,
    allergens: allergens,
  );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'categoryId': categoryId,
    'name': name.toJson(),
    'description': ?description?.toJson(),
    'price': price.toJson(),
    'allergens': [
      for (final allergen in Allergen.values)
        if (allergens.contains(allergen)) allergen.name,
    ],
    'optionGroupIds': ?optionGroupIds,
  };
}

/// Marks an item as sold out, or as available again.
@immutable
class const SetAvailabilityRequest(
  final String id, {
  required final bool isAvailable,
}) {
  /// Decodes a [SetAvailabilityRequest] from JSON.
  factory SetAvailabilityRequest.fromJson(Map<String, Object?> json) =>
      SetAvailabilityRequest(
        field(json, 'id'),
        isAvailable: field(json, 'isAvailable'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'isAvailable': isAvailable};
}

/// Adds a category at the end of the menu, or changes one.
@immutable
class const SaveMenuCategoryRequest({
  /// The category to change, or `null` for a new one.
  required final String? id,
  required final LocalizedText name,

  /// Who makes the items in it. With `null` it stays as it is, and a new
  /// category is the bar's.
  final PrepStation? station,

  /// When guests can order what is in it, or empty for always. With `null` it
  /// stays as it is.
  final List<WeeklyHoursDto>? hours,
}) {
  /// Decodes a [SaveMenuCategoryRequest] from JSON.
  factory SaveMenuCategoryRequest.fromJson(Map<String, Object?> json) =>
      SaveMenuCategoryRequest(
        id: field(json, 'id'),
        name: LocalizedText.fromJson(field(json, 'name')),
        station: stationField(json),
        hours: json['hours'] == null
            ? null
            : listField(json, 'hours', WeeklyHoursDto.fromJson),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name.toJson(),
    'station': ?station?.name,
    if (hours case final hours?)
      'hours': [for (final some in hours) some.toJson()],
  };
}

/// Moves an item within its category, or a category within the menu, by one
/// place.
@immutable
class const MoveMenuEntryRequest(
  final String id, {

  /// Towards the start of the menu, or else towards the end.
  required final bool isUp,
}) {
  /// Decodes a [MoveMenuEntryRequest] from JSON.
  factory MoveMenuEntryRequest.fromJson(Map<String, Object?> json) =>
      MoveMenuEntryRequest(field(json, 'id'), isUp: field(json, 'isUp'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'isUp': isUp};
}

/// Names one item or category.
@immutable
class const MenuEntryIdRequest(final String id) {
  /// Decodes a [MenuEntryIdRequest] from JSON.
  factory MenuEntryIdRequest.fromJson(Map<String, Object?> json) =>
      MenuEntryIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

/// An option as an admin entered it.
@immutable
class const SaveMenuOption({
  /// The option to change, or `null` for a new one.
  required final String? id,
  required final LocalizedText name,

  /// What it adds to the price of an item.
  required final Money price,
  required final Set<Allergen> allergens,
}) {
  /// Decodes a [SaveMenuOption] from JSON. The allergens have to be there, also
  /// if there are none, so that nobody forgets them.
  factory SaveMenuOption.fromJson(Map<String, Object?> json) => SaveMenuOption(
    id: field(json, 'id'),
    name: LocalizedText.fromJson(field(json, 'name')),
    price: Money.fromJson(field(json, 'price')),
    allergens: listField(json, 'allergens', Allergen.fromName).toSet(),
  );

  /// Serializes this option to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name.toJson(),
    'price': price.toJson(),
    'allergens': [
      for (final allergen in Allergen.values)
        if (allergens.contains(allergen)) allergen.name,
    ],
  };
}

/// Adds a group of options, or changes one with all of its options. Whether an
/// option is sold out has its own request, as for items.
@immutable
class const SaveOptionGroupRequest({
  /// The group to change, or `null` for a new one.
  required final String? id,
  required final LocalizedText name,

  /// How many options a guest has to pick.
  required final int min,

  /// How many options a guest can pick.
  required final int max,

  /// In the order in which guests see them. An option that is missing here is
  /// deleted.
  required final List<SaveMenuOption> options,
}) {
  /// Decodes a [SaveOptionGroupRequest] from JSON.
  factory SaveOptionGroupRequest.fromJson(Map<String, Object?> json) =>
      SaveOptionGroupRequest(
        id: field(json, 'id'),
        name: LocalizedText.fromJson(field(json, 'name')),
        min: field(json, 'min'),
        max: field(json, 'max'),
        options: listField(json, 'options', SaveMenuOption.fromJson),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name.toJson(),
    'min': min,
    'max': max,
    'options': [for (final option in options) option.toJson()],
  };
}

import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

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
}) {
  /// Decodes a [SaveMenuCategoryRequest] from JSON.
  factory SaveMenuCategoryRequest.fromJson(Map<String, Object?> json) =>
      SaveMenuCategoryRequest(
        id: field(json, 'id'),
        name: LocalizedText.fromJson(field(json, 'name')),
        station: stationField(json),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name.toJson(),
    'station': ?station?.name,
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

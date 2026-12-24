import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Something that guests can have an item with, such as oat milk.
@immutable
class MenuOptionDto({
  required final String id,
  required final LocalizedText name,

  /// What it adds to the price of the item. Zero if it is free.
  required final Money price,

  /// What it brings along besides the allergens of the item.
  Set<Allergen> allergens = const {},
  final bool isAvailable = true,
}) {
  this {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be empty.');
    }
    if (price.minorUnits < 0) {
      throw ArgumentError.value(price, 'price', 'Must not be negative.');
    }
  }

  /// Decodes and validates a [MenuOptionDto] from JSON.
  factory MenuOptionDto.fromJson(Map<String, Object?> json) => MenuOptionDto(
    id: field(json, 'id'),
    name: LocalizedText.fromJson(field(json, 'name')),
    price: Money.fromJson(field(json, 'price')),
    allergens: listField(json, 'allergens', Allergen.fromName).toSet(),
    isAvailable: field(json, 'isAvailable'),
  );

  /// Besides those of the item.
  final Set<Allergen> allergens = Set.unmodifiable(allergens);

  /// Serializes this option to JSON, with allergens in legal order.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name.toJson(),
    'price': price.toJson(),
    'allergens': [
      for (final allergen in Allergen.values)
        if (allergens.contains(allergen)) allergen.name,
    ],
    'isAvailable': isAvailable,
  };

  /// Copies this option, sold out or not.
  MenuOptionDto withAvailability({required bool isAvailable}) => MenuOptionDto(
    id: id,
    name: name,
    price: price,
    allergens: allergens,
    isAvailable: isAvailable,
  );

  @override
  bool operator ==(Object other) =>
      other is MenuOptionDto &&
      other.id == id &&
      other.name == name &&
      other.price == price &&
      other.allergens.length == allergens.length &&
      other.allergens.containsAll(allergens) &&
      other.isAvailable == isAvailable;

  @override
  int get hashCode => Object.hash(id, name, price, isAvailable);

  @override
  String toString() => 'MenuOptionDto($id, $price, available: $isAvailable)';
}

/// A question about an item, such as which milk, with the options that answer
/// it. Many items can ask the same one.
@immutable
class OptionGroupDto({
  required final String id,
  required final LocalizedText name,

  /// How many options a guest has to pick. With zero they are extras.
  required final int min,

  /// How many options a guest can pick, each of them once.
  required final int max,
  required List<MenuOptionDto> options,
}) {
  this {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be empty.');
    }
    if (!isChoiceRange(min: min, max: max, options: options.length)) {
      throw ArgumentError('Wrong number of choices: $min to $max.', 'max');
    }
  }

  /// Decodes and validates an [OptionGroupDto] from JSON.
  factory OptionGroupDto.fromJson(Map<String, Object?> json) => OptionGroupDto(
    id: field(json, 'id'),
    name: LocalizedText.fromJson(field(json, 'name')),
    min: field(json, 'min'),
    max: field(json, 'max'),
    options: listField(json, 'options', MenuOptionDto.fromJson),
  );

  /// In the order in which guests see them, with those that are sold out.
  final List<MenuOptionDto> options = List.unmodifiable(options);

  /// Whether enough options are left for what a guest has to pick.
  bool get isAnswerable =>
      options.where((option) => option.isAvailable).length >= min;

  /// Serializes this group to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name.toJson(),
    'min': min,
    'max': max,
    'options': [for (final option in options) option.toJson()],
  };

  /// Copies this group with other [options].
  OptionGroupDto withOptions(List<MenuOptionDto> options) =>
      OptionGroupDto(id: id, name: name, min: min, max: max, options: options);

  @override
  bool operator ==(Object other) =>
      other is OptionGroupDto &&
      other.id == id &&
      other.name == name &&
      other.min == min &&
      other.max == max &&
      listEquals(other.options, options);

  @override
  int get hashCode => Object.hash(id, name, min, max, Object.hashAll(options));

  @override
  String toString() => 'OptionGroupDto($id, ${options.length} options)';
}

/// The options with these [ids], in the order of [groups], or `null` if a guest
/// cannot have an item with these [groups] like that: too few or too many of a
/// group, something that is sold out, or something that no group has.
List<MenuOptionDto>? pickOptions(List<OptionGroupDto> groups, Set<String> ids) {
  final picked = <MenuOptionDto>[];
  for (final OptionGroupDto(:min, :max, :options) in groups) {
    final here = options.where((option) => ids.contains(option.id)).toList();
    if (here.length < min ||
        here.length > max ||
        here.any((option) => !option.isAvailable)) {
      return null;
    }
    picked.addAll(here);
  }
  return picked.length == ids.length ? picked : null;
}

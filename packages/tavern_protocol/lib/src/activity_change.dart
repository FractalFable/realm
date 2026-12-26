import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'happy_hours.dart';
import 'json_fields.dart';

/// What somebody changed about something.
enum ChangedPart {
  name,
  description,
  price,

  /// The category that an item is in.
  category,
  allergens,

  /// Which groups of choices and extras an item has.
  choices,

  /// Who makes what is in a category.
  station,

  /// How many options of a group guests have to pick, and how many they can.
  range,

  /// What a group has in it, with prices.
  options;

  /// Parses a [ChangedPart] from its [name].
  static ChangedPart fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'parts', 'Unknown ChangedPart.'));
}

/// More about a change that somebody made. The server stores it as JSON and
/// never changes it afterwards, so what is in it has to stay readable.
///
/// It has no secrets, because every admin can read it. What is `null` or empty
/// says nothing about the change.
@immutable
class ActivityChangeDto({
  /// What it is about, as it is called since then.
  final LocalizedText? item,

  /// What that was called before, if the name changed.
  final LocalizedText? oldItem,

  /// What it costs since then.
  final Money? price,

  /// What it cost before.
  final Money? oldPrice,
  Set<ChangedPart> parts = const {},

  /// How many items an import added, changed and removed.
  final ({int added, int changed, int removed})? counts,

  /// The happy hour as it is since then, or as it was before it went away.
  final HappyHourDto? happyHour,
}) {
  /// Decodes an [ActivityChangeDto] from JSON.
  factory ActivityChangeDto.fromJson(Map<String, Object?> json) {
    T? optional<T>(String key, T Function(Map<String, Object?> json) decode) =>
        switch (field<Map<String, Object?>?>(json, key)) {
          null => null,
          final value => decode(value),
        };
    return ActivityChangeDto(
      item: optional('item', LocalizedText.fromJson),
      oldItem: optional('oldItem', LocalizedText.fromJson),
      price: optional('price', Money.fromJson),
      oldPrice: optional('oldPrice', Money.fromJson),
      parts: listFieldOrEmpty(json, 'parts', ChangedPart.fromName).toSet(),
      counts: optional(
        'counts',
        (counts) => (
          added: field(counts, 'added'),
          changed: field(counts, 'changed'),
          removed: field(counts, 'removed'),
        ),
      ),
      happyHour: optional('happyHour', HappyHourDto.fromJson),
    );
  }

  /// What is different, in the order of [ChangedPart].
  final Set<ChangedPart> parts = Set.unmodifiable(
    ChangedPart.values.where(parts.contains),
  );

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'item': ?item?.toJson(),
    'oldItem': ?oldItem?.toJson(),
    'price': ?price?.toJson(),
    'oldPrice': ?oldPrice?.toJson(),
    if (parts.isNotEmpty) 'parts': [for (final part in parts) part.name],
    if (counts case (:final added, :final changed, :final removed)?)
      'counts': {'added': added, 'changed': changed, 'removed': removed},
    'happyHour': ?happyHour?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is ActivityChangeDto &&
      other.item == item &&
      other.oldItem == oldItem &&
      other.price == price &&
      other.oldPrice == oldPrice &&
      listEquals([...other.parts], [...parts]) &&
      other.counts == counts &&
      other.happyHour == happyHour;

  @override
  int get hashCode => Object.hash(
    item,
    oldItem,
    price,
    oldPrice,
    Object.hashAll(parts),
    counts,
    happyHour,
  );

  @override
  String toString() => 'ActivityChangeDto(${toJson()})';
}

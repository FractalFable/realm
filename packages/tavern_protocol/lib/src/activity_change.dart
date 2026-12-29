import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import 'happy_hours.dart';
import 'json_fields.dart';
import 'tables.dart';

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

  /// When guests can order what is in a category.
  hours,

  /// How many options of a group guests have to pick, and how many they can.
  range,

  /// What a group has in it, with prices.
  options,

  /// The venue's main color.
  color,
  tagline,
  timeZone,
  weatherPlace,
  weatherSource,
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

  /// The feature that somebody turned on or off, or changed.
  final TavernFeature? feature,

  /// The venue or the person, as they are called since then.
  final String? name,

  /// What they were called before, if that changed.
  final String? oldName,

  /// The table, as it is called since then.
  final GuestTableDto? table,

  /// What it was called before, if that changed.
  final GuestTableDto? oldTable,

  /// The dates of special days that are new, different, or gone.
  List<DateTime> days = const [],

  /// What the person may do since then.
  final AccountRole? role,

  /// After how many unused minutes people are signed out.
  final int? minutes,
}) {
  /// Decodes an [ActivityChangeDto] from JSON. Leaves out parts and features
  /// that only a newer server knows, so that the rest stays readable.
  factory ActivityChangeDto.fromJson(Map<String, Object?> json) {
    T? optional<S, T>(String key, T Function(S value) decode) =>
        switch (field<S?>(json, key)) {
          null => null,
          final value => decode(value),
        };
    return ActivityChangeDto(
      item: optional('item', LocalizedText.fromJson),
      oldItem: optional('oldItem', LocalizedText.fromJson),
      price: optional('price', Money.fromJson),
      oldPrice: optional('oldPrice', Money.fromJson),
      parts: {
        for (final name in listFieldOrEmpty<String, String>(
          json,
          'parts',
          (it) => it,
        ))
          ?ChangedPart.values.asNameMap()[name],
      },
      counts: optional('counts', _countsOf),
      happyHour: optional('happyHour', HappyHourDto.fromJson),
      feature: TavernFeature.values
          .asNameMap()[field<String?>(json, 'feature')],
      name: field(json, 'name'),
      oldName: field(json, 'oldName'),
      table: optional('table', GuestTableDto.fromJson),
      oldTable: optional('oldTable', GuestTableDto.fromJson),
      days: listFieldOrEmpty(json, 'days', _dateOf),
      role: optional('role', AccountRole.fromName),
      minutes: field(json, 'minutes'),
    );
  }

  static ({int added, int changed, int removed}) _countsOf(
    Map<String, Object?> json,
  ) => (
    added: field(json, 'added'),
    changed: field(json, 'changed'),
    removed: field(json, 'removed'),
  );

  static DateTime _dateOf(String text) => dateField({'days': text}, 'days');

  /// What is different, in the order of [ChangedPart].
  final Set<ChangedPart> parts = Set.unmodifiable(
    ChangedPart.values.where(parts.contains),
  );

  /// The first one first.
  final List<DateTime> days = List.unmodifiable([...days]..sort());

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
    'feature': ?feature?.name,
    'name': ?name,
    'oldName': ?oldName,
    'table': ?table?.toJson(),
    'oldTable': ?oldTable?.toJson(),
    if (days.isNotEmpty) 'days': [for (final day in days) dateText(day)],
    'role': ?role?.name,
    'minutes': ?minutes,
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
      other.happyHour == happyHour &&
      other.feature == feature &&
      other.name == name &&
      other.oldName == oldName &&
      other.table == table &&
      other.oldTable == oldTable &&
      listEquals(other.days, days) &&
      other.role == role &&
      other.minutes == minutes;

  @override
  int get hashCode => Object.hash(
    item,
    oldItem,
    price,
    oldPrice,
    Object.hashAll(parts),
    counts,
    happyHour,
    feature,
    name,
    table,
    Object.hashAll(days),
    role,
    minutes,
  );

  @override
  String toString() => 'ActivityChangeDto(${toJson()})';
}

import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Some hours of the week in which things on the menu cost less, in the venue's
/// local time.
@immutable
class HappyHourDto({
  /// Made by the server, or `null` for one that it does not have yet.
  required final String? id,

  /// The days on which it starts. It can end on the next one.
  required Set<Weekday> days,
  required final OpeningPeriod hours,

  /// How much less things cost, in percent. Options cost the same as always.
  required final int percentOff,
  Set<String>? categoryIds,
}) {
  this {
    if (days.isEmpty) {
      throw ArgumentError.value(days, 'days', 'Expected at least one.');
    }
    if (!isPercentOff(percentOff)) {
      throw ArgumentError.value(percentOff, 'percentOff', 'Expected 1 to 100.');
    }
    if (categoryIds != null && categoryIds.isEmpty) {
      throw ArgumentError.value(
        categoryIds,
        'categoryIds',
        'Expected at least one, or null for all.',
      );
    }
  }

  /// Decodes a [HappyHourDto] from JSON.
  factory HappyHourDto.fromJson(Map<String, Object?> json) => HappyHourDto(
    id: field(json, 'id'),
    days: listField<String, Weekday>(
      json,
      'days',
      (name) =>
          Weekday.values.asNameMap()[name] ??
          (throw ArgumentError.value(name, 'days', 'Unknown weekday.')),
    ).toSet(),
    hours: OpeningPeriod(
      opensAt: OpeningPeriod.parseTime(field(json, 'starts'), 'starts'),
      closesAt: OpeningPeriod.parseTime(field(json, 'ends'), 'ends'),
    ),
    percentOff: field(json, 'percentOff'),
    categoryIds: json['categoryIds'] == null
        ? null
        : listField<String, String>(json, 'categoryIds', (id) => id).toSet(),
  );

  /// The days on which it starts, in the order of the week.
  final Set<Weekday> days = Set.unmodifiable(
    Weekday.values.where(days.contains),
  );

  /// The categories whose items cost less, or `null` for the whole menu.
  final Set<String>? categoryIds = categoryIds == null
      ? null
      : Set.unmodifiable(categoryIds);

  /// Whether it is on when the venue's own clock shows [local], as if that were
  /// UTC.
  bool isOnAt(DateTime local) {
    final today = DateTime.utc(local.year, local.month, local.day);
    final minute = local.hour * 60 + local.minute;
    // One that began yesterday can still be on.
    return [0, 1].any((daysAgo) {
      final sinceMidnight = minute + daysAgo * OpeningPeriod.minutesPerDay;
      return days.contains(
            Weekday.of(today.subtract(Duration(days: daysAgo))),
          ) &&
          sinceMidnight >= hours.opensAt &&
          sinceMidnight < hours.opensAt + hours.length;
    });
  }

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'days': [for (final day in days) day.name],
    'starts': hours.opens,
    'ends': hours.closes,
    'percentOff': percentOff,
    'categoryIds': categoryIds?.toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is HappyHourDto &&
      other.id == id &&
      listEquals([...other.days], [...days]) &&
      other.hours == hours &&
      other.percentOff == percentOff &&
      (other.categoryIds == null) == (categoryIds == null) &&
      other.categoryIds?.length == categoryIds?.length &&
      (categoryIds ?? const {}).every((other.categoryIds ?? const {}).contains);

  @override
  int get hashCode => Object.hash(
    id,
    Object.hashAll(days),
    hours,
    percentOff,
    categoryIds == null ? null : Object.hashAllUnordered(categoryIds!),
  );

  @override
  String toString() => 'HappyHourDto(${toJson()})';
}

/// Every happy hour of a venue.
@immutable
class HappyHoursDto({
  /// Whether they count now: the venue has turned them on, and has a clock.
  required final bool isOn,
  required List<HappyHourDto> happyHours,
}) {
  /// Decodes a [HappyHoursDto] from JSON.
  factory HappyHoursDto.fromJson(Map<String, Object?> json) => HappyHoursDto(
    isOn: field(json, 'isOn'),
    happyHours: listField(json, 'happyHours', HappyHourDto.fromJson),
  );

  /// In the order in which they start.
  final List<HappyHourDto> happyHours = List.unmodifiable(happyHours);

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'isOn': isOn,
    'happyHours': [for (final hour in happyHours) hour.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is HappyHoursDto &&
      other.isOn == isOn &&
      listEquals(other.happyHours, happyHours);

  @override
  int get hashCode => Object.hash(isOn, Object.hashAll(happyHours));
}

/// Works out prices while some happy hours are on.
extension HappyHourPrices on Iterable<HappyHourDto> {
  /// What an item of a category costs now instead of [price], or `null` if that
  /// is what it costs. If more than one counts, the lowest price does.
  Money? priceNow(String categoryId, Money price) {
    final percentOff = [
      for (final HappyHourDto(:categoryIds, :percentOff) in this)
        if (categoryIds?.contains(categoryId) ?? true) percentOff,
    ].fold(0, (most, percent) => percent > most ? percent : most);
    final now = priceWithPercentOff(price, percentOff);
    return now == price ? null : now;
  }
}

/// Names a happy hour.
@immutable
class const HappyHourIdRequest(final String id) {
  /// Decodes a [HappyHourIdRequest] from JSON.
  factory HappyHourIdRequest.fromJson(Map<String, Object?> json) =>
      HappyHourIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// The same hours on some days of every week, in the venue's local time.
@immutable
class WeeklyHoursDto({
  /// The days on which they start. They can end on the next one.
  required Set<Weekday> days,
  required final OpeningPeriod hours,
}) {
  this {
    if (days.isEmpty) {
      throw ArgumentError.value(days, 'days', 'Expected at least one.');
    }
  }

  /// Decodes a [WeeklyHoursDto] from JSON.
  factory WeeklyHoursDto.fromJson(Map<String, Object?> json) => WeeklyHoursDto(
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
  );

  /// The days on which they start, in the order of the week.
  final Set<Weekday> days = Set.unmodifiable(
    Weekday.values.where(days.contains),
  );

  /// Whether it is within these hours when the venue's own clock shows [local],
  /// as if that were UTC.
  bool isOnAt(DateTime local) {
    final today = DateTime.utc(local.year, local.month, local.day);
    final minute = local.hour * 60 + local.minute;
    // What began yesterday can still be on.
    return [0, 1].any((daysAgo) {
      final sinceMidnight = minute + daysAgo * OpeningPeriod.minutesPerDay;
      return days.contains(
            Weekday.of(today.subtract(Duration(days: daysAgo))),
          ) &&
          sinceMidnight >= hours.opensAt &&
          sinceMidnight < hours.opensAt + hours.length;
    });
  }

  /// These hours as text, such as `Mon–Fri 11:00–15:00`, with short names of the
  /// days from Monday in [names].
  String describe(List<String> names) {
    final runs = <List<int>>[];
    for (final Weekday(:index) in days) {
      if (runs.isNotEmpty && runs.last.last == index - 1) {
        runs.last.add(index);
      } else {
        runs.add([index]);
      }
    }
    final when = [
      for (final run in runs)
        if (run.length > 2)
          '${names[run.first]}–${names[run.last]}'
        else
          for (final day in run) names[day],
    ].join(', ');
    return '$when ${hours.opens}–${hours.closes}';
  }

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'days': [for (final day in days) day.name],
    'starts': hours.opens,
    'ends': hours.closes,
  };

  @override
  bool operator ==(Object other) =>
      other is WeeklyHoursDto &&
      listEquals([...other.days], [...days]) &&
      other.hours == hours;

  @override
  int get hashCode => Object.hash(Object.hashAll(days), hours);

  @override
  String toString() => 'WeeklyHoursDto(${toJson()})';
}

/// When something is served.
extension ServingHours on List<WeeklyHoursDto> {
  /// Whether something with these hours is served when the venue's own clock
  /// shows [local], as if that were UTC. Without any, it always is.
  bool areOnAt(DateTime local) =>
      isEmpty || any((hours) => hours.isOnAt(local));
}

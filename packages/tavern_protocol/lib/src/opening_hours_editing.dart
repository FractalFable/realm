import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'opening_hours.dart';

/// The most special days that can be saved at once, such as for a long holiday.
const maxSpecialDaysAtOnce = 62;

/// Other hours for a normal week. The special days stay.
@immutable
class const SaveWeeklyHoursRequest._(final OpeningHoursDto _hours) {
  /// Creates a validated request. A day that is missing in [weekly] is closed.
  factory SaveWeeklyHoursRequest(Map<Weekday, List<OpeningPeriod>> weekly) =>
      SaveWeeklyHoursRequest._(OpeningHoursDto(weekly: weekly));

  /// Decodes and validates the request from JSON.
  factory SaveWeeklyHoursRequest.fromJson(Map<String, Object?> json) =>
      SaveWeeklyHoursRequest._(
        OpeningHoursDto.fromJson({
          'weekly': json['weekly'],
          'specialDays': const <Object?>[],
        }),
      );

  /// The hours, in order, without closed days.
  Map<Weekday, List<OpeningPeriod>> get weekly => _hours.weekly;

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'weekly': _hours.toJson()['weekly']};

  @override
  bool operator ==(Object other) =>
      other is SaveWeeklyHoursRequest && other._hours == _hours;

  @override
  int get hashCode => _hours.hashCode;
}

/// Adds, changes, moves or deletes special days, all of it or nothing.
///
/// To change days, both remove and add them. A day that is only added must not
/// be there yet, so that nobody loses what somebody else has just entered.
@immutable
class const ChangeSpecialDaysRequest._({
  /// Dates to take out first, as midnight UTC. Fine if one is gone already.
  required final List<DateTime> remove,

  /// Days to put in after that, in order.
  required final List<SpecialDayDto> add,
}) {
  /// Creates a validated request.
  factory ChangeSpecialDaysRequest({
    List<DateTime> remove = const [],
    List<SpecialDayDto> add = const [],
  }) {
    for (final (name, days) in [('remove', remove), ('add', add)]) {
      if (days.length > maxSpecialDaysAtOnce) {
        throw ArgumentError.value(days.length, name, 'Too many days.');
      }
    }
    return ChangeSpecialDaysRequest._(
      remove: List.unmodifiable([
        for (final day in remove) DateTime.utc(day.year, day.month, day.day),
      ]),
      add: OpeningHoursDto(specialDays: add).specialDays,
    );
  }

  /// Decodes and validates the request from JSON.
  factory ChangeSpecialDaysRequest.fromJson(Map<String, Object?> json) =>
      ChangeSpecialDaysRequest(
        remove: listField<String, DateTime>(
          json,
          'remove',
          (date) => dateField({'remove': date}, 'remove'),
        ),
        add: listField(json, 'add', SpecialDayDto.fromJson),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'remove': remove.map(dateText).toList(),
    'add': [for (final day in add) day.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ChangeSpecialDaysRequest &&
      listEquals(other.remove, remove) &&
      listEquals(other.add, add);

  @override
  int get hashCode => Object.hash(Object.hashAll(remove), Object.hashAll(add));
}

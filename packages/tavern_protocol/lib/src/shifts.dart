import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// A kind of shift that the venue often has, such as "Evening, 16:00 to 00:00".
///
/// It only fills in the form for a new shift. Shifts have their own copy, so
/// changing or deleting a type leaves them as they were.
@immutable
class const ShiftTypeDto({
  required final String id,
  required final String name,

  /// From when to when. Ending at or before the start means the next day.
  required final OpeningPeriod hours,
}) {
  /// Decodes a [ShiftTypeDto] from JSON.
  factory ShiftTypeDto.fromJson(Map<String, Object?> json) => ShiftTypeDto(
    id: field(json, 'id'),
    name: field(json, 'name'),
    hours: _hoursFromJson(json),
  );

  /// Serializes this type to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    ..._hoursToJson(hours),
  };

  @override
  bool operator ==(Object other) =>
      other is ShiftTypeDto &&
      other.id == id &&
      other.name == name &&
      other.hours == hours;

  @override
  int get hashCode => Object.hash(id, name, hours);

  @override
  String toString() => 'ShiftTypeDto($id, $name, $hours)';
}

/// Someone on the schedule. Everyone who works at the venue sees this, so it
/// has no email address.
@immutable
class const ShiftPersonDto({
  required final String accountId,

  /// `null` for an admin who has not said what they are called.
  required final String? displayName,

  /// Whether they can get new shifts. False once their account is switched off.
  required final bool isActive,
}) {
  /// Decodes a [ShiftPersonDto] from JSON.
  factory ShiftPersonDto.fromJson(Map<String, Object?> json) => ShiftPersonDto(
    accountId: field(json, 'accountId'),
    displayName: field(json, 'displayName'),
    isActive: field(json, 'isActive'),
  );

  /// Serializes this person to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'displayName': displayName,
    'isActive': isActive,
  };

  @override
  bool operator ==(Object other) =>
      other is ShiftPersonDto &&
      other.accountId == accountId &&
      other.displayName == displayName &&
      other.isActive == isActive;

  @override
  int get hashCode => Object.hash(accountId, displayName, isActive);

  @override
  String toString() => 'ShiftPersonDto(${toJson()})';
}

/// When one person works.
@immutable
class const ShiftDto({
  required final String id,
  required final String accountId,

  /// The date it starts on, as midnight UTC.
  required final DateTime day,

  /// What it is called, such as `Evening`, or `null`.
  required final String? name,

  /// From when to when, in the venue's local time. Ending at or before the
  /// start means the next day.
  required final OpeningPeriod hours,
}) {
  /// Decodes a [ShiftDto] from JSON.
  factory ShiftDto.fromJson(Map<String, Object?> json) => ShiftDto(
    id: field(json, 'id'),
    accountId: field(json, 'accountId'),
    day: dateField(json, 'day'),
    name: field(json, 'name'),
    hours: _hoursFromJson(json),
  );

  /// Serializes this shift to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'accountId': accountId,
    'day': dateText(day),
    'name': ?name,
    ..._hoursToJson(hours),
  };

  @override
  bool operator ==(Object other) =>
      other is ShiftDto &&
      other.id == id &&
      other.accountId == accountId &&
      other.day == day &&
      other.name == name &&
      other.hours == hours;

  @override
  int get hashCode => Object.hash(id, accountId, day, name, hours);

  @override
  String toString() => 'ShiftDto(${toJson()})';
}

/// Who works when during seven days.
@immutable
class ScheduleDto({
  /// The first of the seven days, as midnight UTC.
  required final DateTime firstDay,
  required List<ShiftPersonDto> people,
  required List<ShiftTypeDto> types,
  required List<ShiftDto> shifts,
}) {
  /// Decodes a [ScheduleDto] from JSON.
  factory ScheduleDto.fromJson(Map<String, Object?> json) => ScheduleDto(
    firstDay: dateField(json, 'firstDay'),
    people: listField(json, 'people', ShiftPersonDto.fromJson),
    types: listField(json, 'types', ShiftTypeDto.fromJson),
    shifts: listField(json, 'shifts', ShiftDto.fromJson),
  );

  /// Everyone who can get shifts or has one in these days, by name.
  final List<ShiftPersonDto> people = List.unmodifiable(people);

  /// By when they start, then by name.
  final List<ShiftTypeDto> types = List.unmodifiable(types);

  /// By when they start, then by the person's name.
  final List<ShiftDto> shifts = List.unmodifiable(shifts);

  /// Serializes this schedule to JSON.
  Map<String, Object?> toJson() => {
    'firstDay': dateText(firstDay),
    'people': [for (final person in people) person.toJson()],
    'types': [for (final type in types) type.toJson()],
    'shifts': [for (final shift in shifts) shift.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ScheduleDto &&
      other.firstDay == firstDay &&
      listEquals(other.people, people) &&
      listEquals(other.types, types) &&
      listEquals(other.shifts, shifts);

  @override
  int get hashCode => Object.hash(
    firstDay,
    Object.hashAll(people),
    Object.hashAll(types),
    Object.hashAll(shifts),
  );
}

/// Asks for the seven days that start with [firstDay].
@immutable
class const ScheduleRequest(final DateTime firstDay) {
  /// Decodes a [ScheduleRequest] from JSON.
  factory ScheduleRequest.fromJson(Map<String, Object?> json) =>
      ScheduleRequest(dateField(json, 'firstDay'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'firstDay': dateText(firstDay)};
}

/// Adds a shift, or changes one.
@immutable
class const SaveShiftRequest({
  /// The shift to change, or `null` for a new one.
  required final String? id,
  required final String accountId,

  /// Only its date counts.
  required final DateTime day,
  required final String? name,
  required final OpeningPeriod hours,
}) {
  /// Decodes a [SaveShiftRequest] from JSON.
  factory SaveShiftRequest.fromJson(Map<String, Object?> json) =>
      SaveShiftRequest(
        id: field(json, 'id'),
        accountId: field(json, 'accountId'),
        day: dateField(json, 'day'),
        name: field(json, 'name'),
        hours: _hoursFromJson(json),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'accountId': accountId,
    'day': dateText(day),
    'name': ?name,
    ..._hoursToJson(hours),
  };
}

/// Adds a kind of shift, or changes one.
@immutable
class const SaveShiftTypeRequest({
  /// The type to change, or `null` for a new one.
  required final String? id,
  required final String name,
  required final OpeningPeriod hours,
}) {
  /// Decodes a [SaveShiftTypeRequest] from JSON.
  factory SaveShiftTypeRequest.fromJson(Map<String, Object?> json) =>
      SaveShiftTypeRequest(
        id: field(json, 'id'),
        name: field(json, 'name'),
        hours: _hoursFromJson(json),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name,
    ..._hoursToJson(hours),
  };
}

/// Names one shift, or one type.
@immutable
class const ShiftIdRequest(final String id) {
  /// Decodes a [ShiftIdRequest] from JSON.
  factory ShiftIdRequest.fromJson(Map<String, Object?> json) =>
      ShiftIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

OpeningPeriod _hoursFromJson(Map<String, Object?> json) => OpeningPeriod(
  opensAt: OpeningPeriod.parseTime(field(json, 'starts'), 'starts'),
  closesAt: OpeningPeriod.parseTime(field(json, 'ends'), 'ends'),
);

Map<String, Object?> _hoursToJson(OpeningPeriod hours) => {
  'starts': hours.opens,
  'ends': hours.closes,
};

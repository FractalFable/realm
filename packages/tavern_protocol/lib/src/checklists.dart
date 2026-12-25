import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Tasks that staff have to do again and again, such as before opening.
@immutable
class ChecklistDto({
  required final String id,
  required final String name,
  required List<String> tasks,
  required final ChecklistSchedule schedule,

  /// When an admin last changed it. Nobody is late with a round that had ended
  /// by then.
  required final DateTime changedAt,
}) {
  /// Decodes a [ChecklistDto] from JSON.
  factory ChecklistDto.fromJson(Map<String, Object?> json) => ChecklistDto(
    id: field(json, 'id'),
    name: field(json, 'name'),
    tasks: _tasksField(json),
    schedule: _scheduleField(json),
    changedAt: _timeField(json, 'changedAt'),
  );

  /// What to do, in order. No two are the same.
  final List<String> tasks = List.unmodifiable(tasks);

  /// Serializes this checklist to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'tasks': tasks,
    'schedule': _scheduleToJson(schedule),
    'changedAt': changedAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is ChecklistDto &&
      other.id == id &&
      other.name == name &&
      listEquals(other.tasks, tasks) &&
      other.schedule == schedule &&
      other.changedAt.isAtSameMomentAs(changedAt);

  @override
  int get hashCode => Object.hash(id, name, Object.hashAll(tasks), schedule);

  @override
  String toString() => 'ChecklistDto(${toJson()})';
}

/// A task that somebody has done in one round of a checklist.
@immutable
class const ChecklistTickDto({
  required final String checklistId,

  /// The day of the round, as midnight UTC. See [ChecklistRound.day].
  required final DateTime day,

  /// When the round begins. See [ChecklistRound.startMinute].
  required final int startMinute,

  /// The task as it was called then.
  required final String task,

  /// Who did it, or `null` if they have not said what they are called.
  required final String? doneBy,
  required final DateTime doneAt,
}) {
  /// Decodes a [ChecklistTickDto] from JSON.
  factory ChecklistTickDto.fromJson(Map<String, Object?> json) =>
      ChecklistTickDto(
        checklistId: field(json, 'checklistId'),
        day: dateField(json, 'day'),
        startMinute: field(json, 'startMinute'),
        task: field(json, 'task'),
        doneBy: field(json, 'doneBy'),
        doneAt: _timeField(json, 'doneAt'),
      );

  /// Serializes this tick to JSON.
  Map<String, Object?> toJson() => {
    'checklistId': checklistId,
    'day': dateText(day),
    'startMinute': startMinute,
    'task': task,
    'doneBy': ?doneBy,
    'doneAt': doneAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is ChecklistTickDto &&
      other.checklistId == checklistId &&
      other.day == day &&
      other.startMinute == startMinute &&
      other.task == task &&
      other.doneBy == doneBy &&
      other.doneAt.isAtSameMomentAs(doneAt);

  @override
  int get hashCode => Object.hash(checklistId, day, startMinute, task, doneBy);

  @override
  String toString() => 'ChecklistTickDto(${toJson()})';
}

/// All checklists of the venue, and what is done.
@immutable
class ChecklistsDto({
  required List<ChecklistDto> checklists,
  required List<ChecklistTickDto> ticks,
}) {
  /// Decodes a [ChecklistsDto] from JSON.
  factory ChecklistsDto.fromJson(Map<String, Object?> json) => ChecklistsDto(
    checklists: listField(json, 'checklists', ChecklistDto.fromJson),
    ticks: listField(json, 'ticks', ChecklistTickDto.fromJson),
  );

  /// By when they begin, and then by name.
  final List<ChecklistDto> checklists = List.unmodifiable(checklists);

  /// What is done in every round that can still be open, or on the day that was
  /// asked for. Oldest first.
  final List<ChecklistTickDto> ticks = List.unmodifiable(ticks);

  /// Serializes the checklists to JSON.
  Map<String, Object?> toJson() => {
    'checklists': [for (final checklist in checklists) checklist.toJson()],
    'ticks': [for (final tick in ticks) tick.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ChecklistsDto &&
      listEquals(other.checklists, checklists) &&
      listEquals(other.ticks, ticks);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(checklists), Object.hashAll(ticks));
}

/// Asks what was done on one day.
@immutable
class const ChecklistDayRequest(final DateTime day) {
  /// Decodes a [ChecklistDayRequest] from JSON.
  factory ChecklistDayRequest.fromJson(Map<String, Object?> json) =>
      ChecklistDayRequest(dateField(json, 'day'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'day': dateText(day)};
}

/// Says that a task is done in one round of a checklist, or that it is not
/// after all.
@immutable
class const TickTaskRequest({
  required final String checklistId,

  /// See [ChecklistRound.day].
  required final DateTime day,

  /// See [ChecklistRound.startMinute].
  required final int startMinute,
  required final String task,
  required final bool isDone,
}) {
  /// Decodes a [TickTaskRequest] from JSON.
  factory TickTaskRequest.fromJson(Map<String, Object?> json) =>
      TickTaskRequest(
        checklistId: field(json, 'checklistId'),
        day: dateField(json, 'day'),
        startMinute: field(json, 'startMinute'),
        task: field(json, 'task'),
        isDone: field(json, 'isDone'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'checklistId': checklistId,
    'day': dateText(day),
    'startMinute': startMinute,
    'task': task,
    'isDone': isDone,
  };
}

/// Adds a checklist, or changes everything about one.
@immutable
class const SaveChecklistRequest({
  /// The checklist to change, or `null` for a new one.
  required final String? id,
  required final String name,

  /// What to do, in order. What is done stays done for every task that keeps
  /// its text.
  required final List<String> tasks,
  required final ChecklistSchedule schedule,
}) {
  /// Decodes a [SaveChecklistRequest] from JSON.
  factory SaveChecklistRequest.fromJson(Map<String, Object?> json) =>
      SaveChecklistRequest(
        id: field(json, 'id'),
        name: field(json, 'name'),
        tasks: _tasksField(json),
        schedule: _scheduleField(json),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name,
    'tasks': tasks,
    'schedule': _scheduleToJson(schedule),
  };
}

/// Names one checklist.
@immutable
class const ChecklistIdRequest(final String id) {
  /// Decodes a [ChecklistIdRequest] from JSON.
  factory ChecklistIdRequest.fromJson(Map<String, Object?> json) =>
      ChecklistIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

List<String> _tasksField(Map<String, Object?> json) =>
    listField<String, String>(json, 'tasks', (task) => task);

DateTime _timeField(Map<String, Object?> json, String key) =>
    DateTime.tryParse(field(json, key)) ??
    (throw ArgumentError.value(json[key], key, 'Expected a time.'));

ChecklistSchedule _scheduleField(Map<String, Object?> json) {
  final schedule = field<Map<String, Object?>>(json, 'schedule');
  return ChecklistSchedule(
    days: {
      ...listField<String, Weekday>(
        schedule,
        'days',
        (name) =>
            Weekday.values.asNameMap()[name] ??
            (throw ArgumentError.value(name, 'days', 'Unknown weekday.')),
      ),
    },
    hours: OpeningPeriod(
      opensAt: OpeningPeriod.parseTime(field(schedule, 'starts'), 'starts'),
      closesAt: OpeningPeriod.parseTime(field(schedule, 'ends'), 'ends'),
    ),
    everyMinutes: field(schedule, 'everyMinutes'),
  );
}

Map<String, Object?> _scheduleToJson(ChecklistSchedule schedule) => {
  'days': [
    for (final day in Weekday.values)
      if (schedule.days.contains(day)) day.name,
  ],
  'starts': schedule.hours.opens,
  'ends': schedule.hours.closes,
  'everyMinutes': ?schedule.everyMinutes,
};

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');

/// A Wednesday, on which nothing is late at the start.
final wednesday = DateTime.utc(2026, 6, 17);

ChecklistDto sample(
  String name, {
  String starts = '16:00',
  String ends = '17:00',
  int? every,
  Set<Weekday>? days,
  List<String> tasks = const ['Lights', 'Till'],
  DateTime? changedAt,
}) => ChecklistDto(
  id: 'id of $name',
  name: name,
  tasks: tasks,
  schedule: ChecklistSchedule(
    days: days ?? Weekday.values.toSet(),
    hours: .parse(opens: starts, closes: ends),
    everyMinutes: every,
  ),
  changedAt: changedAt ?? DateTime(2026, 6),
);

/// What somebody did in the round that begins at [start] on Wednesday.
ChecklistTickDto done(
  ChecklistDto checklist,
  String task, {
  int start = 16 * 60,
  String? by = 'Ana',
}) => ChecklistTickDto(
  checklistId: checklist.id,
  day: wednesday,
  startMinute: start,
  task: task,
  doneBy: by,
  doneAt: DateTime(2026, 6, 17, 16, 5),
);

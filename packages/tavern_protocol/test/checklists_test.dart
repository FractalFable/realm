import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

void main() {
  final day = DateTime.utc(2026, 6, 17);
  ChecklistSchedule schedule({int? every}) => ChecklistSchedule(
    days: {.sunday, .monday},
    hours: .parse(opens: '17:00', closes: '02:00'),
    everyMinutes: every,
  );
  ChecklistDto checklist({int? every}) => ChecklistDto(
    id: 'a',
    name: 'Cleaning',
    tasks: const ['Tables', 'Floor'],
    schedule: schedule(every: every),
    changedAt: DateTime.utc(2026, 6, 1, 12),
  );
  ChecklistTickDto tick({String? doneBy}) => ChecklistTickDto(
    checklistId: 'a',
    day: day,
    startMinute: 1500,
    task: 'Floor',
    doneBy: doneBy,
    doneAt: DateTime.utc(2026, 6, 18, 0, 5),
  );
  Map<String, Object?> wire(Map<String, Object?> json) =>
      jsonDecode(jsonEncode(json)) as Map<String, Object?>;
  Matcher names(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  test('checklists and ticks survive the wire', () {
    final all = ChecklistsDto(
      checklists: [checklist(), checklist(every: 120)],
      ticks: [
        tick(),
        tick(doneBy: 'Ana'),
      ],
    );
    expect(ChecklistsDto.fromJson(wire(all.toJson())), all);
    expect(all, isNot(ChecklistsDto(checklists: all.checklists, ticks: [])));
    expect(checklist(), isNot(checklist(every: 120)));
    expect(tick(), isNot(tick(doneBy: 'Ana')));
  });

  test('requests survive the wire', () {
    final asked = ChecklistDayRequest.fromJson(
      wire(ChecklistDayRequest(day).toJson()),
    );
    expect(asked.day, day);
    final ticked = TickTaskRequest.fromJson(
      wire(
        TickTaskRequest(
          checklistId: 'a',
          day: day,
          startMinute: 1500,
          task: 'Floor',
          isDone: true,
        ).toJson(),
      ),
    );
    expect(
      (ticked.checklistId, ticked.day, ticked.startMinute, ticked.task),
      ('a', day, 1500, 'Floor'),
    );
    expect(ticked.isDone, isTrue);
    for (final id in [null, 'a']) {
      final saved = SaveChecklistRequest.fromJson(
        wire(
          SaveChecklistRequest(
            id: id,
            name: 'Cleaning',
            tasks: const ['Tables'],
            schedule: schedule(every: 60),
          ).toJson(),
        ),
      );
      expect((saved.id, saved.name), (id, 'Cleaning'));
      expect(saved.tasks, ['Tables']);
      expect(saved.schedule, schedule(every: 60));
    }
    final named = ChecklistIdRequest.fromJson(
      wire(const ChecklistIdRequest('a').toJson()),
    );
    expect(named.id, 'a');
  });

  test('names the bad field', () {
    for (final (field, value) in [
      ('id', null),
      ('name', 7),
      ('tasks', [7]),
      ('schedule', null),
      ('changedAt', 'today'),
    ]) {
      expect(
        () => ChecklistDto.fromJson({...checklist().toJson(), field: value}),
        names(field),
      );
    }
    final times = checklist().toJson()['schedule']! as Map<String, Object?>;
    for (final (field, value) in [
      ('days', ['someday']),
      ('days', <Object?>[]),
      ('starts', '25:00'),
      ('ends', null),
      ('everyMinutes', 5),
      ('everyMinutes', '60'),
    ]) {
      expect(
        () => ChecklistDto.fromJson({
          ...checklist().toJson(),
          'schedule': {...times, field: value},
        }),
        names(field),
        reason: '$field: $value',
      );
    }
    for (final (field, value) in [
      ('day', '2026-02-30'),
      ('startMinute', '17:00'),
      ('doneAt', 'now'),
    ]) {
      expect(
        () => ChecklistTickDto.fromJson({...tick().toJson(), field: value}),
        names(field),
      );
    }
  });
}

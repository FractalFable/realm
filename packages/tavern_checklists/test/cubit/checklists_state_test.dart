import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  ChecklistsReady at(
    int hour,
    List<ChecklistDto> checklists, {
    int minute = 0,
    int day = 17,
    List<ChecklistTickDto> ticks = const [],
  }) => ChecklistsReady(
    ChecklistsDto(checklists: checklists, ticks: ticks),
    now: DateTime.utc(2026, 6, day, hour, minute),
  );

  test('sorts what is due now by its end, and the rest by its start', () {
    final lists = [
      sample('Closing', starts: '23:00', ends: '02:00'),
      sample('Deep clean', days: {.monday}),
      sample('Cleaning', starts: '12:00', ends: '22:00', every: 120),
      sample('Opening', days: {.wednesday}),
    ];
    final now = at(16, lists, minute: 30);
    expect(
      [for (final round in now.current) round.checklist.name],
      // Nobody has done last night's closing.
      ['Closing', 'Opening', 'Cleaning'],
    );
    expect(now.current.map((round) => round.isLate), [true, false, false]);
    expect(now.waiting, 3);
    final (list, round) = now.later.single;
    expect(list.name, 'Deep clean');
    expect(round.startsAt, DateTime.utc(2026, 6, 22, 16));
  });

  test('a repeated round replaces the one before it', () {
    final cleaning = sample('Cleaning', ends: '20:00', every: 60);
    final ticks = [done(cleaning, 'Lights'), done(cleaning, 'Till')];
    expect(at(16, [cleaning], minute: 59, ticks: ticks).waiting, 0);
    final next = at(17, [cleaning], ticks: ticks).current.single;
    expect(next.doneTasks, 0);
    expect(next.isLate, isFalse);
  });

  test('after midnight, it is still the evening before', () {
    final closing = sample('Closing', starts: '23:00', ends: '02:00');
    final ticks = [done(closing, 'Lights', start: 23 * 60)];
    final round = at(1, [closing], day: 18, ticks: ticks).current.single;
    expect(round.round.day, wednesday);
    expect(round.doneTasks, 1);
    expect(round.isLate, isFalse);
  });

  test('nobody is late with a list from after its end', () {
    ChecklistDto from(int hour, int minute) =>
        sample('Opening', changedAt: DateTime(2026, 6, 17, hour, minute));
    expect(at(18, [from(17, 0)]).current, isEmpty);
    expect(at(18, [from(17, 0)]).later, hasLength(1));
    expect(at(18, [from(16, 59)]).current.single.isLate, isTrue);
  });

  test('done late is done, and stays there to take back', () {
    final opening = sample('Opening');
    final round = at(
      18,
      [opening],
      ticks: [
        done(opening, 'Lights'),
        done(opening, 'Till'),
        done(opening, 'Gone'), // No longer on the list.
      ],
    ).current.single;
    expect((round.isDone, round.isLate, round.doneTasks), (true, false, 2));
  });
}

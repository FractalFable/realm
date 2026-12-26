import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  ChecklistSchedule schedule(
    String starts,
    String ends, {
    int? every,
    Set<Weekday>? days,
  }) => ChecklistSchedule(
    days: days ?? Weekday.values.toSet(),
    hours: .parse(opens: starts, closes: ends),
    everyMinutes: every,
  );
  final wednesday = DateTime.utc(2026, 6, 17);
  DateTime at(int hour, [int minute = 0, int day = 17]) =>
      DateTime.utc(2026, 6, day, hour, minute);

  test('a name is one trimmed line', () {
    expect(normalizeChecklistName(' Opening '), 'Opening');
    expect(normalizeChecklistName('š' * 60), isNotNull);
    for (final input in ['', ' ', 'š' * 61, 'a\nb', '1\u202e2']) {
      expect(normalizeChecklistName(input), isNull, reason: '${input.runes}');
    }
  });

  test('tasks are different lines, and there has to be one', () {
    expect(normalizeChecklistTasks([' Lights', '', 'Till\r']), [
      'Lights',
      'Till',
    ]);
    final most = [for (var i = 0; i < 60; i++) '$i'.padLeft(200, 'š')];
    expect(normalizeChecklistTasks(most), most);
    for (final input in [
      const <String>[],
      [' '],
      ['Lights', 'Lights '],
      [...most, 'Lights'],
      ['š' * 201],
      ['\u200b'],
    ]) {
      expect(normalizeChecklistTasks(input), isNull);
    }
  });

  test('has one round, also past midnight', () {
    final [round] = schedule('23:00', '02:00').roundsOn(wednesday);
    expect(round.startsAt, at(23));
    expect(round.endsAt, at(2, 0, 18));
    expect(round.day, wednesday);
    expect(schedule('23:00', '02:00').roundsOn(at(12, 30)), [round]);
  });

  test('repeats until the end', () {
    final list = schedule('17:00', '00:30', every: 120);
    expect(
      [
        for (final round in list.roundsOn(wednesday))
          (round.startMinute, round.endMinute),
      ],
      [(1020, 1140), (1140, 1260), (1260, 1380), (1380, 1470)],
    );
    expect(list.roundAt(wednesday, 1140)?.startsAt, at(19));
    expect(list.roundAt(wednesday, 1141), isNull);
    expect(
      schedule('00:00', '00:00', every: 15).roundsOn(wednesday),
      hasLength(96),
    );
  });

  test('only on its days', () {
    final list = schedule('08:00', '10:00', days: {.monday, .wednesday});
    expect(list.roundsOn(wednesday), hasLength(1));
    expect(list.roundsOn(DateTime.utc(2026, 6, 18)), isEmpty);
    expect(list.latestAt(at(7)).day, DateTime.utc(2026, 6, 15));
    expect(list.latestAt(at(8)).day, wednesday);
    expect(list.nextAfter(at(7)).day, wednesday);
    expect(list.nextAfter(at(8)).day, DateTime.utc(2026, 6, 22));
    final weekly = schedule('08:00', '10:00', days: {.wednesday});
    expect(weekly.latestAt(at(7)).day, DateTime.utc(2026, 6, 10));
    expect(weekly.nextAfter(at(8)).day, DateTime.utc(2026, 6, 24));
  });

  test('after midnight, the round of the day before goes on', () {
    final list = schedule('17:00', '02:00', every: 60);
    final round = list.latestAt(at(1, 30, 18));
    expect((round.day, round.startMinute), (wednesday, 1500));
    expect(list.nextAfter(at(0, 30, 18)), round);
    expect(list.nextAfter(at(1, 0, 18)).startsAt, at(17, 0, 18));
  });

  test('staff can be told for two hours after a round', () {
    final list = schedule('17:00', '02:00', every: 180);
    List<int> ended(DateTime now) => [
      for (final round in list.justEndedAt(now)) round.startMinute,
    ];
    expect(ended(at(19, 59)), isEmpty);
    expect(ended(at(20)), [17 * 60]);
    expect(ended(at(21, 59)), [17 * 60]);
    expect(ended(at(22)), isEmpty);
    // After midnight, it is still the round of the day before.
    expect(ended(at(2, 0, 18)), [23 * 60]);
    expect(list.justEndedAt(at(2, 0, 18)).single.day, wednesday);
    // In spring, the clock can go from 01:59 to 03:00.
    expect(ended(at(3, 0, 18)), [23 * 60]);
    // Short ones can end faster than that.
    final short = schedule('08:00', '10:00', every: 30);
    expect(short.justEndedAt(at(9, 10)), hasLength(2));
  });

  test('is open until a day after its end', () {
    final [round] = schedule('08:00', '10:00').roundsOn(wednesday);
    expect(round.isOpenAt(at(7, 59)), isFalse);
    expect(round.isOpenAt(at(8)), isTrue);
    expect(round.isOpenAt(at(9, 59, 18)), isTrue);
    expect(round.isOpenAt(at(10, 0, 18)), isFalse);
  });

  test('can be open wherever the venue is', () {
    final weekly = schedule('08:00', '10:00', days: {.wednesday});
    final [round] = weekly.roundsOn(wednesday);
    // 08:00 comes first at UTC+14, and 10:00 last at UTC-12.
    expect(weekly.canBeOpenAt(round, at(17, 59, 16)), isFalse);
    expect(weekly.canBeOpenAt(round, at(18, 0, 16)), isTrue);
    expect(weekly.canBeOpenAt(round, at(21, 59, 18)), isTrue);
    expect(weekly.canBeOpenAt(round, at(22, 0, 18)), isFalse);
  });

  test('is closed once the next round has begun everywhere', () {
    final hourly = schedule('08:00', '12:00', every: 60);
    final round = hourly.roundAt(wednesday, 8 * 60)!;
    // 09:00 comes last at UTC-12.
    expect(hourly.canBeOpenAt(round, at(20, 59)), isTrue);
    expect(hourly.canBeOpenAt(round, at(21)), isFalse);
  });

  test('refuses a schedule without days, or that repeats wrongly', () {
    Matcher names(String name) =>
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name));
    expect(() => schedule('08:00', '10:00', days: {}), names('days'));
    for (final every in [-60, 0, 14, 120, 121]) {
      expect(
        () => schedule('08:00', '10:00', every: every),
        names('everyMinutes'),
      );
    }
    expect(schedule('08:00', '10:00', every: 119), isNotNull);
  });

  test('schedules are equal by what they say', () {
    final one = schedule('08:00', '10:00', days: {.monday, .friday});
    expect(one, schedule('08:00', '10:00', days: {.friday, .monday}));
    expect(
      one.hashCode,
      schedule('08:00', '10:00', days: {.friday, .monday}).hashCode,
    );
    for (final other in [
      schedule('08:00', '10:00', days: {.monday}),
      schedule('08:00', '11:00', days: {.monday, .friday}),
      schedule('08:00', '10:00', days: {.monday, .friday}, every: 60),
    ]) {
      expect(one, isNot(other));
    }
  });
}

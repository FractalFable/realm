import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

OpeningPeriod _period(String opens, String closes) =>
    OpeningPeriod.parse(opens: opens, closes: closes);

final _hours = OpeningHoursDto(
  weekly: {
    Weekday.friday: [_period('17:00', '02:00'), _period('10:00', '14:00')],
    Weekday.monday: [_period('10:00', '22:00')],
    Weekday.sunday: const [],
  },
  specialDays: [
    SpecialDayDto(
      date: DateTime.utc(2026, 12, 31),
      periods: [_period('18:00', '04:00')],
    ),
    SpecialDayDto(
      date: DateTime.utc(2026, 12, 25),
      note: LocalizedText(const {'en': 'Christmas', 'sl': 'Božič'}),
    ),
  ],
);

void main() {
  test('survives a JSON round trip, in order', () {
    final json = jsonEncode(_hours.toJson());
    final decoded = OpeningHoursDto.fromJson(
      jsonDecode(json) as Map<String, Object?>,
    );
    expect(decoded, _hours);
    expect(decoded.hashCode, _hours.hashCode);
    expect(decoded.weekly.keys, [Weekday.monday, Weekday.friday]);
    expect(decoded.weekly[Weekday.friday]!.first.opens, '10:00');
    expect(decoded.specialDays.first.date, DateTime.utc(2026, 12, 25));
    expect(json, contains('"date":"2026-12-25"'));
  });

  test('a special day replaces the whole weekday', () {
    expect(_hours.periodsOn(DateTime(2026, 12, 18, 23)), hasLength(2));
    expect(_hours.periodsOn(DateTime(2026, 12, 25, 12)), isEmpty);
    expect(_hours.periodsOn(DateTime(2026, 12, 31)).single.closes, '04:00');
    expect(_hours.periodsOn(DateTime(2026, 12, 20)), isEmpty);
    expect(_hours.isEmpty, isFalse);
    expect(OpeningHoursDto().isEmpty, isTrue);
  });

  test('a special day does not cut short the night before', () {
    final hours = OpeningHoursDto(
      weekly: {
        Weekday.friday: [_period('20:00', '05:00')],
      },
      specialDays: [
        SpecialDayDto(
          date: DateTime.utc(2026, 12, 26),
          periods: [_period('04:00', '12:00')],
        ),
      ],
    );
    expect(hours.periodsOn(DateTime(2026, 12, 25)).single.closes, '05:00');
    expect(hours.periodsOn(DateTime(2026, 12, 26)).single.opens, '04:00');
  });

  test('knows whether the venue is open', () {
    for (final (time, isOpen) in [
      (DateTime(2026, 12, 18, 9, 59), false), // A Friday.
      (DateTime(2026, 12, 18, 10), true),
      (DateTime(2026, 12, 18, 14), false),
      (DateTime(2026, 12, 18, 23, 59), true),
      (DateTime(2026, 12, 19, 1, 59), true), // Still Friday's hours.
      (DateTime(2026, 12, 19, 2), false),
      (DateTime(2026, 12, 25, 12), false), // Christmas.
      (DateTime(2027, 1, 1, 3), true), // New Year's Eve goes on.
    ]) {
      expect(_hours.isOpenAt(time), isOpen, reason: '$time');
    }
    expect(OpeningHoursDto().isOpenAt(DateTime(2026)), isNull);
    final onlySpecial = _hours.copyWith(weekly: const {});
    expect(onlySpecial.isOpenAt(DateTime(2026, 12, 18, 12)), isNull);
    expect(onlySpecial.isOpenAt(DateTime(2026, 12, 25, 12)), isFalse);
    expect(onlySpecial.isOpenAt(DateTime(2027, 1, 1, 3)), isTrue);
  });

  test('compares and copies every field', () {
    final day = _hours.specialDays.first;
    expect(day.copyWith(note: () => null).note, isNull);
    expect(day.copyWith(date: DateTime(2027)), isNot(day));
    expect(_hours.copyWith(), _hours);
    expect(_hours.copyWith(weekly: const {}), isNot(_hours));
    expect(_hours.copyWith(specialDays: const []), isNot(_hours));
  });

  test('rejects overlaps and duplicate dates', () {
    final late = [_period('20:00', '03:00')];
    final early = [_period('02:00', '05:00')];
    expect(
      () => OpeningHoursDto(
        weekly: {Weekday.sunday: late, Weekday.monday: early},
      ),
      throwsArgumentError,
    );
    SpecialDayDto day(int day, List<OpeningPeriod> periods) =>
        SpecialDayDto(date: DateTime.utc(2027, 1, day), periods: periods);
    expect(
      () => OpeningHoursDto(specialDays: [day(2, early), day(1, late)]),
      throwsArgumentError,
    );
    expect(
      () => OpeningHoursDto(specialDays: [day(1, late), day(1, const [])]),
      throwsArgumentError,
    );
  });

  test('rejects bad wire data', () {
    Map<String, Object?> special(Object? date) => {
      'weekly': const <String, Object?>{},
      'specialDays': [
        {'date': date, 'periods': const <Object?>[]},
      ],
    };
    expect(OpeningHoursDto.fromJson(special('2028-02-29')).isEmpty, isFalse);
    for (final bad in <Map<String, Object?>>[
      const {},
      {'weekly': const <String, Object?>{}},
      {
        'weekly': const {'funday': <Object?>[]},
        'specialDays': const <Object?>[],
      },
      {
        'weekly': const {
          'monday': [
            {'opens': '10:00'},
          ],
        },
        'specialDays': const <Object?>[],
      },
      for (final date in [
        ...['2027-02-29', '2026-1-1', '20261225', '1999-12-31', '', 5, null],
        '2026-12-25T10:00',
      ])
        special(date),
    ]) {
      expect(
        () => OpeningHoursDto.fromJson(bad),
        throwsArgumentError,
        reason: '$bad',
      );
    }
  });
}

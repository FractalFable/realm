import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

OpeningPeriod _period(String opens, String closes) =>
    OpeningPeriod.parse(opens: opens, closes: closes);

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) => endpoint.decodeRequest(
  jsonDecode(jsonEncode(endpoint.encodeRequest(body))) as Map<String, Object?>,
);

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('requests survive the trip', () {
    for (final weekly in [
      {
        Weekday.friday: [_period('17:00', '02:00'), _period('10:00', '14:00')],
      },
      <Weekday, List<OpeningPeriod>>{},
    ]) {
      final request = SaveWeeklyHoursRequest(weekly);
      expect(_send(saveWeeklyHours, request), request);
      expect(_send(saveWeeklyHours, request).hashCode, request.hashCode);
    }
    final request = ChangeSpecialDaysRequest(
      remove: [DateTime(2026, 12, 24, 13)],
      add: [
        SpecialDayDto(
          date: DateTime.utc(2026, 12, 25),
          note: LocalizedText(const {'en': 'Christmas'}),
        ),
        SpecialDayDto(
          date: DateTime.utc(2026, 12, 24),
          periods: [_period('10:00', '14:00')],
        ),
      ],
    );
    final sent = _send(changeSpecialDays, request);
    expect(sent, request);
    expect(sent.hashCode, request.hashCode);
    expect(sent.remove, [DateTime.utc(2026, 12, 24)]);
    expect(sent.add.first.date, DateTime.utc(2026, 12, 24));
  });

  test('names the bad field', () {
    for (final bad in [
      null,
      const {'someday': <Object?>[]},
      const {
        'monday': [
          {'opens': '10:00', 'closes': '14:00'},
          {'opens': '13:00', 'closes': '15:00'},
        ],
      },
    ]) {
      expect(
        () => SaveWeeklyHoursRequest.fromJson({'weekly': bad}),
        _refuses('weekly'),
      );
    }
    const none = <Object?>[];
    for (final bad in [
      null,
      [1],
      ['2026-02-30'],
    ]) {
      expect(
        () => ChangeSpecialDaysRequest.fromJson({'remove': bad, 'add': none}),
        _refuses('remove'),
      );
    }
    expect(
      () => ChangeSpecialDaysRequest.fromJson(const {'remove': none}),
      _refuses('add'),
    );
    final day = SpecialDayDto(date: DateTime.utc(2027));
    expect(
      () => ChangeSpecialDaysRequest(add: [day, day]),
      _refuses('specialDays'),
    );
    List<DateTime> dates(int count) => [
      for (var i = 0; i < count; i++) DateTime.utc(2027, 1, 1 + i),
    ];
    expect(
      ChangeSpecialDaysRequest(remove: dates(maxSpecialDaysAtOnce)).remove,
      hasLength(maxSpecialDaysAtOnce),
    );
    expect(
      () => ChangeSpecialDaysRequest(remove: dates(maxSpecialDaysAtOnce + 1)),
      _refuses('remove'),
    );
  });
}

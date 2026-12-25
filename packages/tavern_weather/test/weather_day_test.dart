import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_weather/tavern_weather.dart';

import 'sample_weather.dart';

WeatherDay? _day(List<WeatherPeriodDto> periods, {int day = 0}) =>
    WeatherDay.of(
      WeatherForecastDto(credit: 'Example Weather', periods: periods),
      monday.add(Duration(days: day)),
    );

void main() {
  test('takes the hours of one day, and sums up its daytime', () {
    final periods = [
      weather(7, temperature: -9, precipitation: 9, kind: .snow),
      weather(8, temperature: -0.4),
      weather(9, hours: 6, temperature: 6.6, precipitation: 0.3),
      weather(15, hours: 6, temperature: 3, kind: .cloudy),
      weather(21, day: 1, temperature: 30, kind: .fog),
    ];
    final day = _day(periods)!;
    expect(day.hours.map((h) => h.time), [
      '07:00',
      '08:00',
      '09:00–15:00',
      '15:00–21:00',
    ]);
    expect((day.high, day.low), (7, 0));
    expect(day.precipitation, 0.3);
    expect(day.kind, WeatherKind.clear);
    expect(_day(periods, day: 1)!.kind, WeatherKind.fog);
  });

  test('sorts by the time at the venue', () {
    final forecast = WeatherForecastDto(
      credit: 'Example Weather',
      periods: [
        for (final hour in [4, 10])
          WeatherPeriodDto(
            startsAt: DateTime.utc(2026, 12, 28, hour),
            hours: 6,
            kind: .clear,
            temperature: 1,
            precipitation: 0,
            windSpeed: 0,
          ),
      ],
    );
    WeatherDay? inTokyo(DateTime day) => WeatherDay.of(
      forecast,
      day,
      toLocal: (utc) => utc.add(const Duration(hours: 9)),
    );
    expect(inTokyo(monday)!.hours.map((h) => h.time), [
      '13:00–19:00',
      '19:00–01:00',
    ]);
    expect(inTokyo(monday.add(const Duration(days: 1))), isNull);
  });

  test('has nothing for a day that the forecast does not cover', () {
    expect(_day(const []), isNull);
    expect(_day([weather(1, hours: 6), weather(7, hours: 6)]), isNull);
    expect(_day([weather(23)])!.high, 5); // What is left of today.
  });

  test('bad weather counts once there is enough of it', () {
    WeatherKind kind(List<WeatherKind> kinds) => _day([
      for (final (i, kind) in kinds.indexed) weather(15 + i, kind: kind),
    ])!.kind;
    expect(kind([.clear, .cloudy, .cloudy, .rain]), WeatherKind.cloudy);
    expect(
      kind([.clear, .clear, .clear, .rain, .snow, .snow]),
      WeatherKind.snow,
    );
    expect(
      kind([.clear, .clear, .clear, .rain, .thunder]),
      WeatherKind.thunder,
    );
    expect(_day([weather(23, kind: .rain)])!.kind, WeatherKind.rain);
  });
}

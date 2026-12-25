import 'dart:convert';

import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

WeatherPeriodDto _period({double temperature = -2.5}) => WeatherPeriodDto(
  startsAt: DateTime.utc(2026, 12, 28, 18),
  hours: 6,
  kind: .snow,
  temperature: temperature,
  precipitation: 3, // JSON has it as a whole number.
  windSpeed: 4.1,
);

void main() {
  test('a forecast survives the trip', () {
    final forecast = WeatherForecastDto(
      credit: 'Example Weather',
      periods: [_period()],
    );
    final json = jsonDecode(jsonEncode(getWeather.encodeResponse(forecast)));
    final decoded = getWeather.decodeResponse(json as Map<String, Object?>);
    expect(decoded, forecast);
    expect(decoded.hashCode, forecast.hashCode);
    expect(decoded.periods.single.endsAt, DateTime.utc(2026, 12, 29));
    expect(
      decoded,
      isNot(
        WeatherForecastDto(
          credit: 'Example Weather',
          periods: [_period(temperature: 0)],
        ),
      ),
    );
    expect(getWeather.requiresAuth, isTrue);
  });

  test('refuses bad fields by name', () {
    for (final (key, value) in <(String, Object?)>[
      ('startsAt', 'tomorrow'),
      ('startsAt', '2026-12-28T18:00:00'), // In no time zone.
      ('hours', 0),
      ('hours', 25),
      ('kind', 'frogs'),
      ('temperature', '7'),
      ('precipitation', null),
      ('precipitation', -0.1),
      ('windSpeed', true),
      ('windSpeed', -1),
    ]) {
      expect(
        () => WeatherPeriodDto.fromJson({..._period().toJson(), key: value}),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', key)),
      );
    }
    // Twice the same six hours.
    final twice = {
      'credit': '',
      'periods': [_period().toJson(), _period().toJson()],
    };
    expect(
      () => WeatherForecastDto.fromJson(twice),
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'periods')),
    );
  });
}

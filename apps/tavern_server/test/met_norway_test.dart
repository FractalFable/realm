import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

/// One step of the service's answer, with [periods] by their hours.
Map<String, Object?> _step(
  String time, {
  num temperature = 1.5,
  Map<int, (String symbol, num precipitation)> periods = const {},
}) => {
  'time': time,
  'data': {
    'instant': {
      'details': {
        'air_pressure_at_sea_level': 1017.2,
        'air_temperature': temperature,
        'wind_speed': 3,
      },
    },
    for (final MapEntry(key: hours, value: (symbol, precipitation))
        in periods.entries)
      'next_${hours}_hours': {
        'summary': {'symbol_code': symbol},
        'details': {'precipitation_amount': precipitation},
      },
  },
};

String _answer(List<Object?> steps) => jsonEncode({
  'type': 'Feature',
  'properties': {
    'meta': {'updated_at': '2026-12-28T09:31:02Z'},
    'timeseries': steps,
  },
});

final _now = DateTime.utc(2026, 12, 28, 10);
const _headers = {
  'expires': 'Mon, 28 Dec 2026 10:31:07 GMT',
  'last-modified': 'Mon, 28 Dec 2026 09:59:59 GMT',
};

void main() {
  late http.Request asked;
  MetNorway open(FutureOr<http.Response> Function() answer) => MetNorway(
    MockClient((request) async {
      asked = request;
      return await answer();
    }),
    place: WeatherPlace.tryParse('51.47791234,-0.0015')!,
    publicUrl: Uri.parse('https://tavern.example.com/'),
    clock: () => _now,
    timeout: const Duration(milliseconds: 50),
  );

  final one = _answer([
    _step('2026-12-28T10:00:00Z', periods: {1: ('clearsky_day', 0)}),
  ]);

  test('asks as the terms of the service want it', () async {
    final met = open(() => http.Response(one, 200, headers: _headers));
    final report = await met.fetch();
    expect(asked.url.host, 'api.met.no');
    expect(asked.url.queryParameters, {'lat': '51.4779', 'lon': '-0.0015'});
    expect(
      asked.headers['user-agent'],
      'RealmTavern/1.0 https://tavern.example.com',
    );
    expect(asked.headers, isNot(contains('if-modified-since')));
    expect(report.freshUntil, DateTime.utc(2026, 12, 28, 10, 31, 7));
    expect(report.forecast.credit, contains('MET Norway'));

    final same = await open(
      () => http.Response('', 304, headers: {'expires': _headers['expires']!}),
    ).fetch(last: report);
    expect(asked.headers['if-modified-since'], _headers['last-modified']);
    expect(same.forecast, report.forecast);
    expect(same.version, report.version);
  });

  test('takes hours first and then six hours, and none twice', () async {
    final met = open(
      () => http.Response(
        _answer([
          _step(
            '2026-12-28T10:00:00Z',
            temperature: 4,
            periods: {1: ('fair_day', 0), 6: ('rain', 5.5)},
          ),
          _step('2026-12-28T11:00:00Z', periods: {6: ('lightsnow', 1.2)}),
          // Within the six hours before it.
          _step('2026-12-28T12:00:00Z', periods: {6: ('heavyrain', 9)}),
          _step('2026-12-28T17:00:00Z', periods: {6: ('fog', 0)}),
          _step('2026-12-28T23:00:00Z'),
        ]),
        200,
      ),
    );
    final report = await met.fetch();
    expect(
      [
        for (final p in report.forecast.periods)
          (p.startsAt.hour, p.hours, p.kind, p.temperature, p.precipitation),
      ],
      [
        (10, 1, WeatherKind.clear, 4.0, 0.0),
        (11, 6, WeatherKind.snow, 1.5, 1.2),
        (17, 6, WeatherKind.fog, 1.5, 0.0),
      ],
    );
    expect(report.version, isNull);
    expect(report.freshUntil, _now.add(const Duration(hours: 1)));
  });

  test('knows every kind of symbol', () async {
    const symbols = {
      'clearsky_night': WeatherKind.clear,
      'fair_polartwilight': WeatherKind.clear,
      'partlycloudy_day': WeatherKind.partlyCloudy,
      'cloudy': WeatherKind.cloudy,
      'fog': WeatherKind.fog,
      'lightrainshowers_day': WeatherKind.rain,
      'heavysleet': WeatherKind.sleet,
      'snowshowers_night': WeatherKind.snow,
      'lightssnowshowersandthunder_day': WeatherKind.thunder,
      'heavyrainandthunder': WeatherKind.thunder,
      'rainoffrogs': WeatherKind.rain,
    };
    for (final MapEntry(key: symbol, value: kind) in symbols.entries) {
      final report = await open(
        () => http.Response(
          _answer([
            _step('2026-12-28T10:00:00Z', periods: {1: (symbol, 0)}),
          ]),
          203, // Also when this version of the service is about to end.
        ),
      ).fetch();
      expect(report.forecast.periods.single.kind, kind, reason: symbol);
    }
  });

  test('explains why there is no forecast', () async {
    Matcher fails(String reason) => throwsA(
      isA<WeatherException>().having((e) => e.reason, 'reason', reason),
    );
    for (final (answer, reason)
        in <(FutureOr<http.Response> Function(), String)>[
          (() => http.Response('', 429), 'api.met.no answered with 429.'),
          (() => http.Response('', 304), 'api.met.no answered with 304.'),
          (() => http.Response('<html>', 200), 'api.met.no sent no forecast.'),
          (() => http.Response('[]', 200), 'api.met.no sent no forecast.'),
          (
            () => http.Response(
              _answer([
                null,
                _step('soon', periods: {1: ('fog', 0)}),
                _step('2026-12-28T10:00:00Z', periods: {1: ('frogs', 0)}),
              ]),
              200,
            ),
            'api.met.no sent no forecast.',
          ),
          (
            () => throw const FormatException('Bad gzip.'),
            'api.met.no sent no forecast.',
          ),
          (
            () => throw http.ClientException('No route.'),
            'api.met.no cannot be reached.',
          ),
          (
            () => throw const HandshakeException(),
            'api.met.no cannot be reached.',
          ),
          (
            () => Completer<http.Response>().future,
            'api.met.no did not answer in time.',
          ),
        ]) {
      await expectLater(open(answer).fetch(), fails(reason));
    }
  });
}

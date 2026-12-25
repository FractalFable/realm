import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

Map<String, Object?> _step(
  String valid, {
  Object icon = 'overcast_lightRA_day',
  Object temperature = '4',
  Object precipitation = '0.7',
}) => {
  'valid': valid,
  'clouds_icon_wwsyn_icon': icon,
  't': temperature,
  'ff_val': '18',
  'tp_acc': precipitation,
};

/// One part of the service's answer, with the steps of each day.
Map<String, Object?> _part(List<List<Object?>> days) => {
  'type': 'FeatureCollection',
  'features': [
    {
      'type': 'Feature',
      'properties': {
        'title': 'Example Town',
        'days': [
          for (final steps in days) {'timeline': steps},
        ],
      },
    },
  ],
};

/// What was measured an hour before the first step.
final _measured = _part([
  [_step('2026-12-28T09:00:00+00:00')],
]);
final _now = DateTime.utc(2026, 12, 28, 10);
const _closest = {
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [14.5124, 46.0655],
  },
  'properties': {'title': 'Example Town'},
};

const _forecastUrl =
    'https://vreme.arso.gov.si/api/1.0/location/'
    '?lang=en&location=Example+Town';

void main() {
  final asked = <Uri>[];
  setUp(asked.clear);

  Arso open(Object? forecast, {Object? closest = _closest, int status = 200}) =>
      Arso(
        MockClient((request) async {
          asked.add(request.url);
          final isSearch = request.url.path.endsWith('/locations/');
          return http.Response.bytes(
            utf8.encode(jsonEncode(isSearch ? closest : forecast)),
            status,
          );
        }),
        place: WeatherPlace.tryParse('46.05,14.5')!,
        clock: () => _now,
      );

  test('looks for the closest place once, and names the source', () async {
    final arso = open({
      'observation': _measured,
      'forecast1h': _part([
        [_step('2026-12-28T10:00:00+00:00')],
      ]),
    });
    final report = await arso.fetch();
    await arso.fetch(last: report);
    expect(
      [for (final url in asked) '$url'],
      [
        'https://vreme.arso.gov.si/api/1.0/locations/?lat=46.05&lon=14.5',
        for (var i = 0; i < 2; i++) _forecastUrl,
      ],
    );
    expect(report.forecast.credit, 'Vir: ARSO');
    expect(report.forecast.periods.single.windSpeed, 5);
    expect(report.freshUntil, _now.add(const Duration(minutes: 30)));
  });

  test(
    'takes the hours up to each step, the finest first, and none twice',
    () async {
      final report = await open({
        'observation': _part([
          [_step('2026-12-28T21:00:00+00:00', temperature: '7')],
        ]),
        'forecast1h': _part([
          [
            _step('2026-12-28T22:00:00+00:00', temperature: '-1.5'),
            null,
            _step('soon'),
            _step('2026-12-28T23:00:00+00:00', precipitation: '-'),
            _step('2026-12-28T23:00:00+00:00', precipitation: 'NaN'),
          ],
          [_step('2026-12-28T23:00:00+00:00')],
        ]),
        'forecast3h': _part([
          [
            _step('2026-12-29T00:00:00+00:00'),
            _step('2026-12-29T02:00:00+00:00'),
          ],
        ]),
        'forecast6h': _part([
          [
            _step('2026-12-29T06:00:00+00:00'),
            _step('2026-12-29T08:00:00+00:00'),
          ],
        ]),
      }).fetch();
      expect(
        [
          for (final p in report.forecast.periods)
            (p.startsAt.day, p.startsAt.hour, p.hours, p.temperature),
        ],
        [(28, 21, 1, 7), (28, 22, 1, -1.5), (28, 23, 3, 4), (29, 2, 6, 4)],
      );
    },
  );

  test('knows every kind of icon', () async {
    const icons = {
      'clear_night': WeatherKind.clear,
      'mostClear_day': WeatherKind.clear,
      'partCloudy_day': WeatherKind.partlyCloudy,
      'modCloudy_day': WeatherKind.partlyCloudy,
      'prevCloudy_day': WeatherKind.cloudy,
      'overcast': WeatherKind.cloudy,
      'overcast_lightFG_day': WeatherKind.fog,
      'overcast_lightDZ_day': WeatherKind.rain,
      'prevCloudy_heavySHRA_day': WeatherKind.rain,
      'overcast_modFZRA_night': WeatherKind.sleet,
      'overcast_lightRASN_day': WeatherKind.sleet,
      'overcast_modSN_day': WeatherKind.snow,
      'partCloudy_modTSRA_day': WeatherKind.thunder,
    };
    for (final MapEntry(key: icon, value: kind) in icons.entries) {
      final report = await open({
        'observation': _measured,
        'forecast1h': _part([
          [_step('2026-12-28T10:00:00+00:00', icon: icon)],
        ]),
      }).fetch();
      expect(report.forecast.periods.single.kind, kind, reason: icon);
    }
  });

  test('explains why there is no forecast', () async {
    for (final (arso, reason) in [
      (open(null, status: 500), 'vreme.arso.gov.si answered with 500.'),
      (
        open(null, closest: const <Object?>[]),
        'vreme.arso.gov.si knows no place near the venue.',
      ),
      (
        open(
          null,
          // What the service answers for London.
          closest: const {
            'geometry': {
              'coordinates': [12.81, 46.83],
            },
            'properties': {'title': 'Lienz'},
          },
        ),
        'vreme.arso.gov.si knows no place near the venue.',
      ),
      (open(null), 'vreme.arso.gov.si sent no forecast.'),
      (
        open({
          'observation': _measured,
          'forecast1h': _part([
            [_step('2026-12-28T10:00:00+00:00', icon: 'frogs_day')],
          ]),
        }),
        'vreme.arso.gov.si sent no forecast.',
      ),
    ]) {
      await expectLater(
        arso.fetch(),
        throwsA(
          isA<WeatherException>().having((e) => e.reason, 'reason', reason),
        ),
      );
    }
  });
}

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'weather_http.dart';
import 'weather_provider.dart';

typedef _Moment = ({double temperature, double windSpeed});

/// Asks the Slovenian Environment Agency, the national weather service, which
/// knows many places in Slovenia. It needs no account.
///
/// Its terms: anyone may use the data, and names the source. The service has no
/// documentation, so what this class knows comes from its answers.
class Arso(
  final http.Client _http, {
  required final WeatherPlace _place,
  final DateTime Function() _clock = DateTime.now,

  /// For each of two questions, and nobody waits longer than 15 seconds.
  final Duration _timeout = const Duration(seconds: 7),
}) implements WeatherProvider {
  static const _host = 'vreme.arso.gov.si';

  /// In these words, as the terms want it.
  static const _credit = 'Vir: ARSO';

  /// The service does not say when it has something new.
  static const _freshness = Duration(minutes: 30);

  /// The parts of the answer, from the finest to the one that looks furthest,
  /// and the hours from one step to the next.
  static const _parts = {'forecast1h': 1, 'forecast3h': 3, 'forecast6h': 6};

  /// The service answers for any place on Earth, with whichever it knows that is
  /// the least far away.
  static const _furthestKm = 50;

  /// What the service calls the place closest to the venue.
  String? _name;

  @override
  Future<WeatherReport> fetch({WeatherReport? last}) async {
    final name = _name ??= await _closestPlace();
    final json = await _ask('/api/1.0/location/', {
      'lang': 'en',
      'location': name,
    });
    final periods = _periods(json);
    if (periods.isEmpty) {
      throw const WeatherException('$_host sent no forecast.');
    }
    return WeatherReport(
      forecast: WeatherForecastDto(credit: _credit, periods: periods),
      freshUntil: _clock().add(_freshness),
      version: null,
    );
  }

  Future<String> _closestPlace() async {
    final json = await _ask('/api/1.0/locations/', {
      'lat': '${_place.latitude}',
      'lon': '${_place.longitude}',
    });
    if (json
        case {
          'geometry': {
            'coordinates': [final num longitude, final num latitude],
          },
          'properties': {'title': final String title},
        }
        when _kmTo(latitude, longitude) <= _furthestKm) {
      return title;
    }
    throw const WeatherException('$_host knows no place near the venue.');
  }

  /// Close enough for short distances, for which the Earth is flat.
  double _kmTo(num latitude, num longitude) {
    const kmPerDegree = 111.2;
    final north = latitude - _place.latitude;
    final east =
        (longitude - _place.longitude) * cos(_place.latitude * pi / 180);
    return kmPerDegree * sqrt(north * north + east * east);
  }

  Future<Object?> _ask(String path, Map<String, String> query) async {
    final response = await askWeather(
      _http,
      Uri.https(_host, path, query),
      headers: const {'user-agent': 'RealmTavern/1.0'},
      timeout: _timeout,
    );
    if (response.statusCode != 200) {
      throw WeatherException('$_host answered with ${response.statusCode}.');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const WeatherException('$_host sent no forecast.');
    }
  }

  static List<WeatherPeriodDto> _periods(Object? json) {
    // The current hour starts with what was measured, not with a forecast.
    final moments = {
      for (final part in ['observation', ..._parts.keys])
        for (final step in _steps(json, part))
          if (_moment(step) case (final time, final moment)) time: moment,
    };
    final periods = <WeatherPeriodDto>[];
    for (final MapEntry(key: part, value: hours) in _parts.entries) {
      for (final step in _steps(json, part)) {
        final period = _period(step, hours, moments);
        // The coarse parts start as early as the fine ones, and go on longer.
        if (period != null &&
            (periods.isEmpty ||
                !period.startsAt.isBefore(periods.last.endsAt))) {
          periods.add(period);
        }
      }
    }
    return periods;
  }

  static Iterable<Object?> _steps(Object? json, String part) sync* {
    if (json is! Map<String, Object?>) {
      return;
    }
    if (json[part] case {
      'features': [{'properties': {'days': final List<Object?> days}}, ...],
    }) {
      for (final day in days) {
        if (day case {'timeline': final List<Object?> steps}) {
          yield* steps;
        }
      }
    }
  }

  /// The temperature and the wind at the time of the [step].
  static (DateTime, _Moment)? _moment(Object? step) {
    if (step case {
      'valid': final String valid,
      't': final Object temperature,
      'ff_val': final Object windSpeed,
    }) {
      if ((DateTime.tryParse(valid), _number(temperature), _number(windSpeed))
          case (final time?, final temperature?, final windSpeed? && >= 0)) {
        // From km/h.
        return (time, (temperature: temperature, windSpeed: windSpeed / 3.6));
      }
    }
    return null;
  }

  /// The weather of the [hours] up to the time of the [step], which is when they
  /// end: rain that falls from 14:00 to 15:00 is in the step of 15:00. The
  /// temperature and the wind at 14:00 are in the step before it.
  static WeatherPeriodDto? _period(
    Object? step,
    int hours,
    Map<DateTime, _Moment> moments,
  ) {
    if (step case {
      'valid': final String valid,
      'clouds_icon_wwsyn_icon': final String icon,
      'tp_acc': final Object precipitation,
    }) {
      if ((DateTime.tryParse(valid), _kind(icon), _number(precipitation))
          case (final endsAt?, final kind?, final precipitation? && >= 0)
          when endsAt.isUtc) {
        final startsAt = endsAt.subtract(Duration(hours: hours));
        if (moments[startsAt] case final start?) {
          return WeatherPeriodDto(
            startsAt: startsAt,
            hours: hours,
            kind: kind,
            temperature: start.temperature,
            precipitation: precipitation,
            windSpeed: start.windSpeed,
          );
        }
      }
    }
    return null;
  }

  /// The service writes numbers as text.
  static double? _number(Object value) => switch (value) {
    final num number => number.toDouble(),
    final String text => double.tryParse(text),
    _ => null,
  };

  /// Translates an icon such as `prevCloudy_lightRA_day`: the clouds, then
  /// what falls from them, if anything does, then the time of day.
  static WeatherKind? _kind(String icon) => switch (icon
      .split('_')
      .where((part) => part != 'day' && part != 'night')
      .lastOrNull) {
    'clear' || 'mostClear' => .clear,
    'slightCloudy' || 'partCloudy' || 'modCloudy' => .partlyCloudy,
    'prevCloudy' || 'overcast' => .cloudy,
    final code? when code.contains('TS') => .thunder,
    final code? when code.contains('RASN') || code.contains('FZ') => .sleet,
    final code? when code.contains('SN') => .snow,
    final code? when code.contains(RegExp('RA|DZ|GR')) => .rain,
    final code? when code.contains('FG') => .fog,
    _ => null,
  };
}

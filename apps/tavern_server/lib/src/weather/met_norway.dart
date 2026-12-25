import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'weather_provider.dart';

/// Asks the Norwegian Meteorological Institute, which has forecasts for the
/// whole world, for about nine days, without an account.
///
/// Its terms: say who asks, keep an answer until it expires, and name the
/// source.
class MetNorway(
  final http.Client _http, {
  required final WeatherPlace _place,

  /// The venue's own address, so that the institute knows whom to write to if
  /// something is wrong.
  required final Uri _publicUrl,
  final DateTime Function() _clock = DateTime.now,
  final Duration _timeout = const Duration(seconds: 15),
}) implements WeatherProvider {
  static const _host = 'api.met.no';
  static const _credit = 'Based on data from MET Norway (CC BY 4.0)';

  /// For an answer that does not say when it expires.
  static const _usualFreshness = Duration(hours: 1);

  late final _url = Uri.https(
    _host,
    '/weatherapi/locationforecast/2.0/compact',
    {'lat': '${_place.latitude}', 'lon': '${_place.longitude}'},
  );

  @override
  Future<WeatherReport> fetch({WeatherReport? last}) async {
    final http.Response response;
    try {
      response = await _http
          .get(
            _url,
            headers: {
              'user-agent': 'RealmTavern/1.0 ${_publicUrl.origin}',
              'if-modified-since': ?last?.version,
            },
          )
          .timeout(_timeout);
    } on http.ClientException {
      throw const WeatherException('$_host cannot be reached.');
    } on IOException {
      // Such as a certificate that is not valid, which http passes on as it is.
      throw const WeatherException('$_host cannot be reached.');
    } on FormatException {
      // Such as a compressed answer that is damaged.
      throw const WeatherException('$_host sent no forecast.');
    } on TimeoutException {
      throw const WeatherException('$_host did not answer in time.');
    }
    final status = response.statusCode;
    if (status == 304 && last != null) {
      return WeatherReport(
        forecast: last.forecast,
        freshUntil: _freshUntil(response),
        version: last.version,
      );
    }
    // 203 means that this version of the service ends soon.
    if (status != 200 && status != 203) {
      throw WeatherException('$_host answered with $status.');
    }
    final periods = _periods(response.bodyBytes);
    if (periods.isEmpty) {
      throw const WeatherException('$_host sent no forecast.');
    }
    return WeatherReport(
      forecast: WeatherForecastDto(credit: _credit, periods: periods),
      freshUntil: _freshUntil(response),
      version: response.headers['last-modified'],
    );
  }

  DateTime _freshUntil(http.Response response) {
    try {
      return HttpDate.parse(response.headers['expires'] ?? '');
    } on HttpException {
      return _clock().add(_usualFreshness);
    }
  }

  static List<WeatherPeriodDto> _periods(List<int> body) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(body));
    } on FormatException {
      return const [];
    }
    if (json case {'properties': {'timeseries': final List<Object?> steps}}) {
      final periods = <WeatherPeriodDto>[];
      for (final step in steps) {
        final period = _period(step);
        // Where hours turn into six hours, none may count twice.
        if (period != null &&
            (periods.isEmpty ||
                !period.startsAt.isBefore(periods.last.endsAt))) {
          periods.add(period);
        }
      }
      return periods;
    }
    return const [];
  }

  /// The weather from one step to the next, or `null` if the step does not say,
  /// as the last one never does.
  static WeatherPeriodDto? _period(Object? step) {
    if (step case {
      'time': final String time,
      'data':
          {
            'instant': {
              'details': {
                'air_temperature': final num temperature,
                'wind_speed': final num windSpeed,
              },
            },
          } &&
          final Map<String, Object?> data,
    }) {
      final startsAt = DateTime.tryParse(time);
      for (final hours in const [1, 6]) {
        if (data['next_${hours}_hours']
            case {
              'summary': {'symbol_code': final String symbol},
              'details': {'precipitation_amount': final num precipitation},
            }
            when startsAt != null) {
          return switch (_kind(symbol)) {
            null => null,
            final kind => WeatherPeriodDto(
              startsAt: startsAt,
              hours: hours,
              kind: kind,
              temperature: temperature.toDouble(),
              precipitation: precipitation.toDouble(),
              windSpeed: windSpeed.toDouble(),
            ),
          };
        }
      }
    }
    return null;
  }

  /// Translates a symbol such as `lightrainshowersandthunder_day`.
  static WeatherKind? _kind(String symbol) => switch (symbol.split('_').first) {
    'clearsky' || 'fair' => .clear,
    'partlycloudy' => .partlyCloudy,
    'cloudy' => .cloudy,
    'fog' => .fog,
    final name when name.contains('thunder') => .thunder,
    final name when name.contains('sleet') => .sleet,
    final name when name.contains('snow') => .snow,
    final name when name.contains('rain') => .rain,
    _ => null,
  };
}

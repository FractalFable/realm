import 'dart:io' show stderr;

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../weather_provider.dart';

/// Keeps the last forecast, so that the weather service is asked rarely, and
/// only while staff look at the weather.
class WeatherService(
  final WeatherProvider _provider, {
  final DateTime Function() _clock = DateTime.now,
}) {
  /// At least this long between two questions, whatever the service answers.
  static const _pause = Duration(minutes: 10);

  /// How long a forecast is better than none while the service is down.
  static const _usableFor = Duration(hours: 24);

  WeatherReport? _last;
  late DateTime _lastFetchedAt;
  DateTime? _askAgainAt;
  Future<void>? _asking;

  /// The forecast from now on.
  Future<ApiResult<WeatherForecastDto>> forecast() async {
    if (_askAgainAt case final time? when _clock().isBefore(time)) {
      // Nothing newer yet.
    } else {
      // All who come meanwhile wait for the same answer.
      await (_asking ??= _ask().whenComplete(() => _asking = null));
    }
    final now = _clock();
    if (_last case WeatherReport(:final forecast)
        when now.difference(_lastFetchedAt) < _usableFor) {
      return Ok(
        WeatherForecastDto(
          credit: forecast.credit,
          periods: [
            for (final period in forecast.periods)
              if (period.endsAt.isAfter(now)) period,
          ],
        ),
      );
    }
    return Err(
      ApiError(
        code: .serviceUnavailable,
        message: 'The weather service gave no forecast.',
      ),
    );
  }

  Future<void> _ask() async {
    try {
      final report = await _provider.fetch(last: _last);
      final now = _clock();
      final earliest = now.add(_pause);
      _last = report;
      _lastFetchedAt = now;
      _askAgainAt = report.freshUntil.isAfter(earliest)
          ? report.freshUntil
          : earliest;
    } on WeatherException catch (e) {
      stderr.writeln('No weather forecast: ${e.reason}');
      _askAgainAt = _clock().add(_pause);
    }
  }
}

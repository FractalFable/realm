import 'dart:math';

import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// The weather on one day at the venue, or on what is left of it.
///
/// The short version counts only from 8:00, because hardly anyone plans a
/// venue's night around the weather.
@immutable
class const WeatherDay._(final List<WeatherHours> hours) {
  /// Picks [day] out of [forecast], or returns `null` if that does not reach
  /// into its evening. Only the date of [day] counts.
  ///
  /// [toLocal] turns UTC into the venue's time, which is that of the device.
  static WeatherDay? of(
    WeatherForecastDto forecast,
    DateTime day, {
    DateTime Function(DateTime utc) toLocal = _deviceTime,
  }) {
    final hours = [
      for (final period in forecast.periods)
        if (toLocal(period.startsAt) case final start
            when start.year == day.year &&
                start.month == day.month &&
                start.day == day.day)
          WeatherHours(start.hour * 60 + start.minute, period),
    ];
    return hours.isNotEmpty && hours.last._end > _evening
        ? WeatherDay._(List.unmodifiable(hours))
        : null;
  }

  static DateTime _deviceTime(DateTime utc) => utc.toLocal();

  static const _morning = 8 * 60;
  static const _evening = 18 * 60;

  List<WeatherPeriodDto> get _daytime => [
    for (final hour in hours)
      if (hour._end > _morning) hour.weather,
  ];

  /// The highest temperature, in whole degrees Celsius.
  int get high => _daytime.map((p) => p.temperature).reduce(max).round();

  /// The lowest temperature, in whole degrees Celsius.
  int get low => _daytime.map((p) => p.temperature).reduce(min).round();

  /// How much rain or melted snow falls, in millimeters.
  double get precipitation =>
      _daytime.fold(0, (sum, period) => sum + period.precipitation);

  /// What the day is like. A thunderstorm always counts, and rain or snow from
  /// two hours on. Otherwise it is what there is most of.
  WeatherKind get kind {
    final wet = <WeatherKind, int>{};
    final dry = <WeatherKind, int>{};
    for (final WeatherPeriodDto(:kind, :hours) in _daytime) {
      final counts = switch (kind) {
        .clear || .partlyCloudy || .cloudy || .fog => dry,
        .rain || .sleet || .snow || .thunder => wet,
      };
      counts[kind] = (counts[kind] ?? 0) + hours;
    }
    if (wet.containsKey(WeatherKind.thunder)) {
      return .thunder;
    }
    final isWet = dry.isEmpty || wet.values.fold(0, (a, b) => a + b) >= 2;
    return (isWet ? wet : dry).entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;
  }
}

/// The weather from some time of the day on.
@immutable
class const WeatherHours(
  /// Minutes from midnight to the start, in the venue's time.
  final int startsAt,
  final WeatherPeriodDto weather,
) {
  int get _end => startsAt + weather.hours * 60;

  /// When it is, such as `14:00`, or `12:00–18:00` if it is longer than an
  /// hour.
  String get time {
    final start = OpeningPeriod.formatTime(startsAt);
    return weather.hours == 1
        ? start
        : '$start–${OpeningPeriod.formatTime(_end % OpeningPeriod.minutesPerDay)}';
  }
}

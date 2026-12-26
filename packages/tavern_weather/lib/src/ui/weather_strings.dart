import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../weather_day.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum WeatherStrings {
  en(
    weather: 'Weather',
    wind: 'wind',
    close: 'Close',
    retry: 'Try again',
    failed: 'There is no weather forecast right now.',
    clear: 'Clear',
    partlyCloudy: 'Partly cloudy',
    cloudy: 'Cloudy',
    fog: 'Fog',
    rain: 'Rain',
    sleet: 'Sleet',
    snow: 'Snow',
    thunder: 'Thunderstorm',
  ),
  sl(
    weather: 'Vreme',
    wind: 'veter',
    close: 'Zapri',
    retry: 'Poskusi znova',
    failed: 'Vremenske napovedi trenutno ni.',
    clear: 'Jasno',
    partlyCloudy: 'Delno oblačno',
    cloudy: 'Oblačno',
    fog: 'Megla',
    rain: 'Dež',
    sleet: 'Dež s snegom',
    snow: 'Sneg',
    thunder: 'Nevihta',
  );

  const WeatherStrings({
    required this.weather,
    required this.wind,
    required this.close,
    required this.retry,
    required this.failed,
    required this.clear,
    required this.partlyCloudy,
    required this.cloudy,
    required this.fog,
    required this.rain,
    required this.sleet,
    required this.snow,
    required this.thunder,
  });

  final String weather;
  final String wind;
  final String close;
  final String retry;
  final String failed;
  final String clear;
  final String partlyCloudy;
  final String cloudy;
  final String fog;
  final String rain;
  final String sleet;
  final String snow;
  final String thunder;

  /// The texts in the language of the device, or in English.
  static WeatherStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names [kind].
  String kind(WeatherKind kind) => switch (kind) {
    .clear => clear,
    .partlyCloudy => partlyCloudy,
    .cloudy => cloudy,
    .fog => fog,
    .rain => rain,
    .sleet => sleet,
    .snow => snow,
    .thunder => thunder,
  };

  /// Writes the temperatures of [day], such as `12° / 5°`.
  String range(WeatherDay day) =>
      day.high == day.low ? '${day.high}°' : '${day.high}° / ${day.low}°';

  /// Writes an amount of rain, such as `1.2 mm`, or `null` if it is next to
  /// nothing.
  String? millimeters(double amount) {
    if (amount < 0.1) {
      return null;
    }
    final text = amount < 10
        ? amount.toStringAsFixed(1)
        : amount.toStringAsFixed(0);
    return '${this == sl ? text.replaceAll('.', ',') : text} mm';
  }

  /// Writes a wind speed in meters per second as `wind 12 km/h`.
  String windSpeed(double speed) => '$wind ${(speed * 3.6).round()} km/h';
}

/// A picture of [kind].
IconData weatherIcon(WeatherKind kind) => switch (kind) {
  .clear => RealmIcons.sun,
  .partlyCloudy => RealmIcons.cloudSun,
  .cloudy => RealmIcons.cloud,
  .fog => RealmIcons.cloudFog,
  .rain => RealmIcons.umbrella,
  .sleet => RealmIcons.cloudSnow,
  .snow => RealmIcons.snowflake,
  .thunder => RealmIcons.cloudLightning,
};

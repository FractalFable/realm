import 'package:meta/meta.dart';

/// What the weather is like, as far as a venue cares. Every weather service has
/// its own list, which its provider on the server translates to this one.
enum WeatherKind {
  clear,
  partlyCloudy,
  cloudy,
  fog,
  rain,

  /// Rain and snow at the same time.
  sleet,
  snow,

  /// A thunderstorm, whatever falls with it.
  thunder;

  /// Parses a [WeatherKind] from its [name].
  static WeatherKind fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'kind', 'Unknown WeatherKind.'));
}

/// Where on earth the venue is.
@immutable
class const WeatherPlace._({
  /// Degrees north of the equator, -90 to 90.
  required final double latitude,

  /// Degrees east of Greenwich, -180 to 180.
  required final double longitude,
}) {
  /// Reads a latitude and a longitude in degrees, such as `51.4779, -0.0015`.
  /// Returns `null` for anything else.
  ///
  /// Keeps four decimals, which is about ten meters.
  static WeatherPlace? tryParse(String text) {
    final parts = _pattern.firstMatch(text.trim());
    if (parts == null) {
      return null;
    }
    final latitude = double.parse(parts[1]!);
    final longitude = double.parse(parts[2]!);
    return latitude.abs() <= 90 && longitude.abs() <= 180
        ? WeatherPlace._(
            latitude: _round(latitude),
            longitude: _round(longitude),
          )
        : null;
  }

  static final _pattern = RegExp(
    r'^(-?\d{1,3}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)$',
  );

  static double _round(double degrees) => (degrees * 10000).round() / 10000;

  /// This place in the way that [tryParse] reads it.
  String get text => '$latitude, $longitude';

  @override
  bool operator ==(Object other) =>
      other is WeatherPlace &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);

  @override
  String toString() => 'WeatherPlace($latitude, $longitude)';
}

import 'package:meta/meta.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// A service that knows the weather at the venue.
abstract interface class WeatherProvider {
  /// Asks for the forecast. Throws only a [WeatherException].
  ///
  /// With the [last] report, a service can answer that nothing has changed.
  Future<WeatherReport> fetch({WeatherReport? last});
}

/// What a weather service answered.
@immutable
class const WeatherReport({
  required final WeatherForecastDto forecast,

  /// The service has nothing newer before this, and may not want to be asked.
  required final DateTime freshUntil,

  /// The service's own mark for this forecast, or `null`.
  required final String? version,
});

/// The service gave no forecast. [reason] is for the server's log.
@immutable
class const WeatherException(final String reason) implements Exception {
  @override
  String toString() => 'WeatherException: $reason';
}

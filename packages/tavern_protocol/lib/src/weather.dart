import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// The weather during one or a few hours.
@immutable
class WeatherPeriodDto({
  required DateTime startsAt,

  /// How long it is, 1 to 24. Forecasts get coarser the further they look.
  required final int hours,
  required final WeatherKind kind,

  /// At the start, in degrees Celsius.
  required final double temperature,

  /// How much rain, or melted snow, falls in all of it, in millimeters.
  required final double precipitation,

  /// At the start, in meters per second.
  required final double windSpeed,
}) {
  /// Decodes a [WeatherPeriodDto] from JSON.
  factory WeatherPeriodDto.fromJson(Map<String, Object?> json) {
    final hours = field<int>(json, 'hours');
    if (hours < 1 || hours > 24) {
      throw ArgumentError.value(hours, 'hours', 'Expected 1 to 24.');
    }
    return WeatherPeriodDto(
      startsAt: _timeField(json, 'startsAt'),
      hours: hours,
      kind: WeatherKind.fromName(field(json, 'kind')),
      temperature: field<num>(json, 'temperature').toDouble(),
      precipitation: _amountField(json, 'precipitation'),
      windSpeed: _amountField(json, 'windSpeed'),
    );
  }

  /// When it starts, in UTC. The server does not know the venue's time zone, so
  /// an app sorts the periods into days.
  final DateTime startsAt = startsAt.toUtc();

  /// When it ends, in UTC.
  DateTime get endsAt => startsAt.add(Duration(hours: hours));

  /// Serializes this period to JSON.
  Map<String, Object?> toJson() => {
    'startsAt': startsAt.toIso8601String(),
    'hours': hours,
    'kind': kind.name,
    'temperature': temperature,
    'precipitation': precipitation,
    'windSpeed': windSpeed,
  };

  @override
  bool operator ==(Object other) =>
      other is WeatherPeriodDto &&
      other.startsAt == startsAt &&
      other.hours == hours &&
      other.kind == kind &&
      other.temperature == temperature &&
      other.precipitation == precipitation &&
      other.windSpeed == windSpeed;

  @override
  int get hashCode =>
      Object.hash(startsAt, hours, kind, temperature, precipitation, windSpeed);

  @override
  String toString() => 'WeatherPeriodDto(${toJson()})';
}

/// The weather that a service expects at the venue.
@immutable
class WeatherForecastDto({
  /// Whom to thank for the data, as their license asks. Apps show it as it is.
  required final String credit,
  required List<WeatherPeriodDto> periods,
}) {
  /// Decodes a [WeatherForecastDto] from JSON.
  factory WeatherForecastDto.fromJson(Map<String, Object?> json) =>
      WeatherForecastDto(
        credit: field(json, 'credit'),
        periods: _inOrder(
          listField(json, 'periods', WeatherPeriodDto.fromJson),
        ),
      );

  static List<WeatherPeriodDto> _inOrder(List<WeatherPeriodDto> periods) {
    for (var i = 1; i < periods.length; i++) {
      if (periods[i].startsAt.isBefore(periods[i - 1].endsAt)) {
        throw ArgumentError.value(i, 'periods', 'Out of order.');
      }
    }
    return periods;
  }

  /// By time, and never two at once.
  final List<WeatherPeriodDto> periods = List.unmodifiable(periods);

  /// Serializes this forecast to JSON.
  Map<String, Object?> toJson() => {
    'credit': credit,
    'periods': [for (final period in periods) period.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is WeatherForecastDto &&
      other.credit == credit &&
      listEquals(other.periods, periods);

  @override
  int get hashCode => Object.hash(credit, Object.hashAll(periods));

  @override
  String toString() => 'WeatherForecastDto(${toJson()})';
}

DateTime _timeField(Map<String, Object?> json, String key) {
  final text = field<String>(json, key);
  final time = DateTime.tryParse(text);
  return time != null && time.isUtc
      ? time
      : throw ArgumentError.value(text, key, 'Expected a time in UTC.');
}

double _amountField(Map<String, Object?> json, String key) {
  final amount = field<num>(json, key).toDouble();
  return amount >= 0
      ? amount
      : throw ArgumentError.value(amount, key, 'Expected no less than 0.');
}

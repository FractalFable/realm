import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// A Monday.
final monday = DateTime.utc(2026, 12, 28);

/// Weather that starts at [hour] o'clock on the device, [day] days after
/// [monday].
WeatherPeriodDto weather(
  int hour, {
  int day = 0,
  int hours = 1,
  WeatherKind kind = .clear,
  double temperature = 5,
  double precipitation = 0,
}) => WeatherPeriodDto(
  startsAt: DateTime(2026, 12, 28 + day, hour),
  hours: hours,
  kind: kind,
  temperature: temperature,
  precipitation: precipitation,
  windSpeed: 5,
);

import 'package:realm_protocol/realm_protocol.dart';

import 'weather.dart';

/// `GET /api/v1/weather`: the forecast for the venue. Everyone who is signed in
/// can call this. It exists only if the venue has turned the weather on.
const getWeather = Endpoint<EmptyPayload, WeatherForecastDto>.get(
  '/api/v1/weather',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: WeatherForecastDto.fromJson,
  encodeResponse: _encodeForecast,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeForecast(WeatherForecastDto value) =>
    value.toJson();

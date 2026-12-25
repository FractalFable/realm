import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/weather_service.dart';

/// Registers the route for the weather forecast, which all staff see.
void registerWeatherEndpoints(
  RelicApp app,
  WeatherService weather,
  AuthService auth,
) => app.handleAs(
  getWeather,
  SessionAuthenticator.anyone(auth),
  (_, _, _) => weather.forecast(),
);

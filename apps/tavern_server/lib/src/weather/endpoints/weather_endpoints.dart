import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/weather_service.dart';

/// Registers the route for the weather forecast, which all staff see while
/// the venue wants it.
void registerWeatherEndpoints(
  RelicApp app,
  WeatherService? Function() weather,
  AuthService auth,
) => app.handleAs(
  getWeather,
  SessionAuthenticator.anyone(auth),
  (_, _, _) async => await weather()?.forecast() ?? Err(_off),
);

final _off = ApiError(
  code: .notFound,
  message: 'This venue wants no forecast.',
);

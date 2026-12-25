import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads the forecast for the venue.
abstract interface class WeatherRepository {
  /// Fetches the forecast.
  Future<ApiResult<WeatherForecastDto>> fetch();
}

/// Talks to the Tavern server.
final class ApiWeatherRepository implements WeatherRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiWeatherRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<WeatherForecastDto>> fetch() =>
      _api.call(getWeather, const EmptyPayload());
}

/// Always has the same forecast. For tests and previews.
class FakeWeatherRepository implements WeatherRepository {
  /// Creates a fake with [periods].
  FakeWeatherRepository([this.periods = const []]);

  /// What is coming.
  List<WeatherPeriodDto> periods;

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  @override
  Future<ApiResult<WeatherForecastDto>> fetch() async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null
        ? Ok(WeatherForecastDto(credit: 'Example Weather', periods: periods))
        : Err(error);
  }
}

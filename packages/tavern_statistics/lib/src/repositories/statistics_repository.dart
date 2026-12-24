import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads how much the venue sells. The server lets only admins do that.
abstract interface class StatisticsRepository {
  /// Fetches the days that start at [dayStarts]. The last of these is the end.
  Future<ApiResult<SalesStatisticsDto>> fetch(List<DateTime> dayStarts);
}

/// Talks to the Tavern server.
final class ApiStatisticsRepository implements StatisticsRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiStatisticsRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<SalesStatisticsDto>> fetch(List<DateTime> dayStarts) =>
      _api.call(getSalesStatistics, SalesStatisticsRequest(dayStarts));
}

/// Answers from memory. For tests and previews.
class FakeStatisticsRepository implements StatisticsRepository {
  /// Creates a fake that answers with [currencies], whatever the days are.
  FakeStatisticsRepository([this.currencies = const []]);

  /// The sales in every answer.
  List<CurrencySalesDto> currencies;

  /// The days that were asked for.
  final List<List<DateTime>> requests = [];

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  @override
  Future<ApiResult<SalesStatisticsDto>> fetch(List<DateTime> dayStarts) async {
    requests.add(SalesStatisticsRequest(dayStarts).dayStarts);
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final answer = SalesStatisticsDto(currencies);
    await delay;
    return error == null ? Ok(answer) : Err(error);
  }
}

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads how much the venue sells. The server lets only admins do that.
abstract interface class StatisticsRepository {
  /// Fetches the days that start at [dayStarts]. The last of these is the end.
  Future<ApiResult<SalesStatisticsDto>> fetch(List<DateTime> dayStarts);

  /// Fetches what the venue's till sold from [firstDay] to [lastDay], of which
  /// only the dates count.
  Future<ApiResult<TillStatisticsDto>> fetchTill(
    DateTime firstDay,
    DateTime lastDay,
  );

  /// Fetches the same days as [fetch] in all detail, for the accountant.
  Future<ApiResult<SalesExportDto>> fetchExport(List<DateTime> dayStarts);

  /// Fetches every cash report that was handed in during these days, the newest
  /// first.
  Future<ApiResult<CashReportsDto>> fetchCashReports(List<DateTime> dayStarts);
}

/// Talks to the Tavern server.
final class ApiStatisticsRepository implements StatisticsRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiStatisticsRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<SalesStatisticsDto>> fetch(List<DateTime> dayStarts) =>
      _api.call(getSalesStatistics, SalesStatisticsRequest(dayStarts));

  @override
  Future<ApiResult<TillStatisticsDto>> fetchTill(
    DateTime firstDay,
    DateTime lastDay,
  ) => _api.call(
    getTillStatistics,
    TillStatisticsRequest(firstDay: firstDay, lastDay: lastDay),
  );

  @override
  Future<ApiResult<SalesExportDto>> fetchExport(List<DateTime> dayStarts) =>
      _api.call(getSalesExport, SalesStatisticsRequest(dayStarts));

  @override
  Future<ApiResult<CashReportsDto>> fetchCashReports(
    List<DateTime> dayStarts,
  ) => _api.call(getCashReportExport, SalesStatisticsRequest(dayStarts));
}

/// Answers from memory. For tests and previews.
class FakeStatisticsRepository implements StatisticsRepository {
  /// Creates a fake that answers with [currencies], whatever the days are.
  FakeStatisticsRepository([this.currencies = const []]);

  /// The sales in every answer.
  List<CurrencySalesDto> currencies;

  /// What the till sold in every answer. A venue without a till by default.
  TillStatisticsDto till = TillStatisticsDto(isConnected: false);

  /// The days of the till that were asked for.
  final List<TillStatisticsRequest> tillRequests = [];

  /// The errors for the next calls about the till.
  final List<ApiError> tillErrors = [];

  /// The days that were asked for.
  final List<List<DateTime>> requests = [];

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  /// What the accountant gets.
  SalesExportDto export = SalesExportDto(const []);

  /// The cash reports that the accountant gets, the newest first.
  List<CashReportDto> cashReports = [];

  /// The errors for the next exports, whatever they are.
  final List<ApiError> exportErrors = [];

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

  @override
  Future<ApiResult<TillStatisticsDto>> fetchTill(
    DateTime firstDay,
    DateTime lastDay,
  ) async {
    tillRequests.add(
      TillStatisticsRequest(firstDay: firstDay, lastDay: lastDay),
    );
    final answer = till;
    final error = tillErrors.isEmpty ? null : tillErrors.removeAt(0);
    await delay;
    return error == null ? Ok(answer) : Err(error);
  }

  Future<ApiResult<T>> _exported<T>(List<DateTime> dayStarts, T answer) async {
    requests.add(SalesStatisticsRequest(dayStarts).dayStarts);
    final error = exportErrors.isEmpty ? null : exportErrors.removeAt(0);
    await delay;
    return error == null ? Ok(answer) : Err(error);
  }

  @override
  Future<ApiResult<SalesExportDto>> fetchExport(List<DateTime> dayStarts) =>
      _exported(dayStarts, export);

  @override
  Future<ApiResult<CashReportsDto>> fetchCashReports(
    List<DateTime> dayStarts,
  ) => _exported(
    dayStarts,
    CashReportsDto(reports: cashReports, hasMore: false),
  );
}

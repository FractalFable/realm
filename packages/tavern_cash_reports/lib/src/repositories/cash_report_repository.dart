import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads and hands in cash reports.
abstract interface class CashReportRepository {
  /// Fetches the payments that no report covers yet.
  Future<ApiResult<OpenTakingsDto>> fetchOpen();

  /// Fetches the newest reports with an id below [before], if it is not `null`.
  Future<ApiResult<CashReportsDto>> fetchReports({int? before});

  /// Hands in a count.
  Future<ApiResult<CashReportDto>> save(SaveCashReportRequest request);
}

/// Talks to the Tavern server.
final class ApiCashReportRepository implements CashReportRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiCashReportRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<OpenTakingsDto>> fetchOpen() =>
      _api.call(getOpenTakings, const EmptyPayload());

  @override
  Future<ApiResult<CashReportsDto>> fetchReports({int? before}) =>
      _api.call(getCashReports, CashReportsRequest(before: before));

  @override
  Future<ApiResult<CashReportDto>> save(SaveCashReportRequest request) =>
      _api.call(saveCashReport, request);
}

/// Keeps reports in memory. For tests and previews.
///
/// It does not check as the server does: put errors in [errors].
class FakeCashReportRepository implements CashReportRepository {
  /// Creates a fake with [open] and [reports].
  FakeCashReportRepository({
    this.open = const OpenTakingsDto(own: null, everyone: null),
    this.reports = const [],
  });

  /// What waits to be counted now.
  OpenTakingsDto open;

  /// Every report, the newest first.
  List<CashReportDto> reports;

  /// How many reports one answer has at most.
  int pageSize = 30;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<OpenTakingsDto>> fetchOpen() => _answer(() => open);

  @override
  Future<ApiResult<CashReportsDto>> fetchReports({int? before}) => _answer(() {
    final older = reports.where((r) => before == null || r.id < before);
    return CashReportsDto(
      reports: older.take(pageSize).toList(),
      hasMore: older.length > pageSize,
    );
  });

  @override
  Future<ApiResult<CashReportDto>> save(SaveCashReportRequest request) =>
      _answer(() {
        final takings = open.of(request.scope)!;
        final report = CashReportDto(
          id: (reports.firstOrNull?.id ?? 0) + 1,
          createdAt: takings.lastAt,
          scope: request.scope,
          accountId: takings.people.first.accountId,
          displayName: takings.people.first.displayName,
          takings: takings,
          openingFloat: request.openingFloat,
          counted: request.counted,
          note: request.note,
        );
        reports = [report, ...reports];
        final counted = {for (final p in takings.people) p.accountId};
        final all = open.everyone!;
        final left = all.people.where((p) => !counted.contains(p.accountId));
        open = OpenTakingsDto(
          own: null,
          everyone: left.isEmpty
              ? null
              : TakingsDto(
                  people: left.toList(),
                  firstAt: all.firstAt,
                  lastAt: all.lastAt,
                  lastPaymentId: all.lastPaymentId,
                ),
        );
        return report;
      });
}

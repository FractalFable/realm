import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/cash_report_repository.dart';

/// Lets staff count their cash at the end of a shift.
class CashReportService(final CashReportRepository _reports) {
  /// What the person with this [accountId], and everyone, still has to count.
  Future<OpenTakingsDto> open({required String accountId}) =>
      _reports.open(accountId: accountId);

  /// Hands in what the person with this [accountId] counted.
  Future<ApiResult<CashReportDto>> save(
    SaveCashReportRequest request, {
    required String accountId,
  }) async {
    final typedNote = request.note;
    final note = typedNote == null ? null : normalizeCashReportNote(typedNote);
    if (typedNote != null && note == null) {
      return Err(_invalidNote);
    }
    return await _reports.save(
      SaveCashReportRequest(
        scope: request.scope,
        lastPaymentId: request.lastPaymentId,
        payments: request.payments,
        cash: request.cash,
        card: request.card,
        openingFloat: request.openingFloat,
        counted: request.counted,
        note: note,
      ),
      accountId: accountId,
    );
  }

  /// Earlier reports: all of them for an admin, and otherwise only those that
  /// the person with this [accountId] handed in.
  Future<CashReportsDto> list(
    CashReportsRequest request, {
    required String accountId,
    required bool isAdmin,
  }) => _reports.list(
    accountId: isAdmin ? null : accountId,
    before: request.before,
  );

  /// Every report that was handed in during the days of [request].
  Future<CashReportsDto> export(SalesStatisticsRequest request) => _reports
      .handedIn(first: request.dayStarts.first, end: request.dayStarts.last);
}

final _invalidNote = ApiError(
  code: .validationFailed,
  message: 'Notes are one line with up to $maxCashReportNoteLength characters.',
  fieldErrors: const {'note': 'invalid'},
);

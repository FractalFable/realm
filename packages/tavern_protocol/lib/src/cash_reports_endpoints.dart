import 'package:realm_protocol/realm_protocol.dart';

import 'cash_reports.dart';
import 'statistics.dart';

/// `GET /api/v1/cash-reports/open`: the payments that no report covers yet.
/// Everyone who is signed in can call this and those below, unless they say
/// otherwise.
const getOpenTakings = Endpoint<EmptyPayload, OpenTakingsDto>.get(
  '/api/v1/cash-reports/open',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OpenTakingsDto.fromJson,
  encodeResponse: _encodeOpen,
);

/// `POST /api/v1/cash-reports/save`: hands in a count, and answers with the
/// report. Every payment is in at most one report.
///
/// A `conflict` means that other payments wait now than the person saw. That is
/// also the answer if the same count arrives again, even after new payments of
/// the same amount, so nothing counts twice.
const saveCashReport = Endpoint<SaveCashReportRequest, CashReportDto>.post(
  '/api/v1/cash-reports/save',
  decodeRequest: SaveCashReportRequest.fromJson,
  encodeRequest: _encodeSave,
  decodeResponse: CashReportDto.fromJson,
  encodeResponse: _encodeReport,
);

/// `POST /api/v1/cash-reports/list`: earlier reports. Admins get all of them,
/// and everyone else only those that they handed in.
const getCashReports = Endpoint<CashReportsRequest, CashReportsDto>.post(
  '/api/v1/cash-reports/list',
  decodeRequest: CashReportsRequest.fromJson,
  encodeRequest: _encodeRequest,
  decodeResponse: CashReportsDto.fromJson,
  encodeResponse: _encodeReports,
);

/// `POST /api/v1/cash-reports/export`: every report that was handed in during
/// some days, the newest first, to save as a spreadsheet. Never says that there
/// are more. Only admins can call this.
const getCashReportExport =
    Endpoint<SalesStatisticsRequest, CashReportsDto>.post(
      '/api/v1/cash-reports/export',
      decodeRequest: SalesStatisticsRequest.fromJson,
      encodeRequest: _encodeDays,
      decodeResponse: CashReportsDto.fromJson,
      encodeResponse: _encodeReports,
    );

Map<String, Object?> _encodeDays(SalesStatisticsRequest value) =>
    value.toJson();

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeOpen(OpenTakingsDto value) => value.toJson();

Map<String, Object?> _encodeSave(SaveCashReportRequest value) => value.toJson();

Map<String, Object?> _encodeReport(CashReportDto value) => value.toJson();

Map<String, Object?> _encodeRequest(CashReportsRequest value) => value.toJson();

Map<String, Object?> _encodeReports(CashReportsDto value) => value.toJson();

import 'package:realm_protocol/realm_protocol.dart';

import 'sales_export.dart';
import 'statistics.dart';
import 'till_statistics.dart';

/// `POST /api/v1/statistics/sales`: what the venue sold during some days. Only
/// admins can call this. The days are in the body, because `GET` endpoints have
/// no parameters.
const getSalesStatistics =
    Endpoint<SalesStatisticsRequest, SalesStatisticsDto>.post(
      '/api/v1/statistics/sales',
      decodeRequest: SalesStatisticsRequest.fromJson,
      encodeRequest: _encodeRequest,
      decodeResponse: SalesStatisticsDto.fromJson,
      encodeResponse: _encodeStatistics,
    );

Map<String, Object?> _encodeRequest(SalesStatisticsRequest value) =>
    value.toJson();

Map<String, Object?> _encodeStatistics(SalesStatisticsDto value) =>
    value.toJson();

/// `POST /api/v1/statistics/export`: the same days in all detail, to save as a
/// spreadsheet. Only admins can call this.
const getSalesExport = Endpoint<SalesStatisticsRequest, SalesExportDto>.post(
  '/api/v1/statistics/export',
  decodeRequest: SalesStatisticsRequest.fromJson,
  encodeRequest: _encodeRequest,
  decodeResponse: SalesExportDto.fromJson,
  encodeResponse: _encodeExport,
);

Map<String, Object?> _encodeExport(SalesExportDto value) => value.toJson();

/// `POST /api/v1/statistics/till`: what the venue's till sold during some days,
/// and whether the server could read it. Only admins can call this. The last
/// day that is there is yesterday.
const getTillStatistics =
    Endpoint<TillStatisticsRequest, TillStatisticsDto>.post(
      '/api/v1/statistics/till',
      decodeRequest: TillStatisticsRequest.fromJson,
      encodeRequest: _encodeTillRequest,
      decodeResponse: TillStatisticsDto.fromJson,
      encodeResponse: _encodeTillStatistics,
    );

Map<String, Object?> _encodeTillRequest(TillStatisticsRequest value) =>
    value.toJson();

Map<String, Object?> _encodeTillStatistics(TillStatisticsDto value) =>
    value.toJson();

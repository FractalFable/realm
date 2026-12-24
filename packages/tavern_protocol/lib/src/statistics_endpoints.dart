import 'package:realm_protocol/realm_protocol.dart';

import 'statistics.dart';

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

import 'package:tavern_protocol/tavern_protocol.dart';

import '../../fiscal/sales/till_sales_worker.dart';
import '../repositories/till_statistics_repository.dart';

/// Tells admins what the venue's till sold, and whether that is all of it.
class TillStatisticsService(
  final TillStatisticsRepository _sales, {

  /// The id of the venue's till, or `null` if there is no key for one.
  required final Future<String?> Function() _tillId,

  /// How the calls to the till are going.
  required final Future<ServiceHealthDto> Function() _health,
  final DateTime Function() _now = DateTime.now,
}) {
  /// What was sold during the days of [request].
  Future<TillStatisticsDto> sales(TillStatisticsRequest request) async {
    final till = await _health();
    final over = TillSalesWorker.lastFinishedDay(_now());
    final (:readAt, :readDays, :incompleteDays, :currencies) = await _sales
        .sales(
          request,
          tillId: await _tillId(),
          rereadFrom: over.subtract(
            const Duration(days: TillSalesWorker.daysBack - 1),
          ),
        );
    return TillStatisticsDto(
      isConnected: till.isOn,
      problem: till.problem,
      readAt: readAt,
      unreadDays: [
        if (till.isOn)
          for (
            var day = request.firstDay;
            !day.isAfter(request.lastDay) && !day.isAfter(over);
            day = day.add(const Duration(days: 1))
          )
            if (!readDays.contains(day)) day,
      ],
      incompleteDays: incompleteDays.toList()..sort(),
      currencies: currencies,
    );
  }
}

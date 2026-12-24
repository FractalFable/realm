import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/ticket_repository.dart';

/// Tells the bar and the kitchen what to make.
class TicketService(
  final TicketRepository _tickets, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,
}) {
  /// What every station still has to make.
  Future<TicketListDto> open() => _tickets.open();

  /// Notes that a station has made its part of an order, for the staff member
  /// with this [accountId].
  Future<ApiResult<void>> finish(
    FinishTicketRequest request, {
    required String accountId,
  }) async {
    final result = await _tickets.finish(
      request.orderId,
      request.station,
      accountId: accountId,
    );
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }
}

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// What staff need to take an order.
abstract interface class OrderEntryRepository {
  /// Fetches the menu as it is now, also what is sold out.
  Future<ApiResult<MenuDto>> fetchMenu();

  /// Orders. The same request again never orders twice.
  Future<ApiResult<OrderDto>> take(TakeOrderRequest request);
}

/// Talks to the Tavern server.
final class const ApiOrderEntryRepository(final ApiClient _api)
    implements OrderEntryRepository {
  @override
  Future<ApiResult<MenuDto>> fetchMenu() =>
      _api.call(getMenu, const EmptyPayload());

  @override
  Future<ApiResult<OrderDto>> take(TakeOrderRequest request) =>
      _api.call(takeOrder, request);
}

/// Takes orders in memory. For tests and previews.
class FakeOrderEntryRepository(var MenuDto menu)
    implements OrderEntryRepository {
  /// The errors for the next menus.
  final List<ApiError> menuErrors = [];

  /// The errors for the next orders. Nothing happens then.
  final List<ApiError> errors = [];

  /// Whether the next order arrives without its answer.
  bool losesAnswer = false;

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// The next menu waits for this too, if it is set.
  Future<void>? menuDelay;

  /// Every order that the app has sent, also those that failed.
  final List<TakeOrderRequest> sent = [];

  /// The orders that arrived, by their token.
  final Map<OrderToken, OrderDto> orders = {};

  @override
  Future<ApiResult<MenuDto>> fetchMenu() async {
    final menu = this.menu;
    final error = menuErrors.isEmpty ? null : menuErrors.removeAt(0);
    await delay;
    await menuDelay;
    return error == null ? Ok(menu) : Err(error);
  }

  @override
  Future<ApiResult<OrderDto>> take(TakeOrderRequest request) async {
    sent.add(request);
    final error = errors.isEmpty ? null : errors.removeAt(0);
    if (error != null) {
      await delay;
      return Err(error);
    }
    final order = orders[request.token] ??= OrderDto(
      id: 'taken ${orders.length}',
      number: orders.length + 1,
      table: switch (request) {
        TakeOrderRequest(:final tableId?) => GuestTableDto(
          name: tableId,
          zone: null,
        ),
        TakeOrderRequest(:final pickupName) => GuestTableDto(
          name: pickupName!,
          zone: null,
          isTakeaway: true,
        ),
      },
      status: .placed,
      placedAt: DateTime.now(),
      lines: const [],
      note: request.note,
      total: request.expectedTotal,
      takenBy: 'Ana',
    );
    final isLost = losesAnswer;
    losesAnswer = false;
    await delay;
    return isLost
        ? Err(ApiError(code: .networkError, message: 'Offline.'))
        : Ok(order);
  }
}

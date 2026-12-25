import 'dart:typed_data';

import 'package:realm_auth/realm_auth.dart' show hashSecretToken;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/order_repository.dart';

/// Takes orders from guests, and lets staff move them on.
class OrderService(
  final OrderRepository _orders, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,

  /// Called after a new order is stored, but not when a guest's app sends the
  /// same one again.
  final void Function(OrderDto order)? _onPlaced,
}) {
  /// Places an order at the prices that are on the menu now. Without
  /// [hasOptions], items have no choices and extras. If [checkVenueCode] is not
  /// `null`, it gets the venue's code, and says whether the guest gave the right
  /// one. An order that is new gets [refusal], if there is one.
  Future<ApiResult<OrderDto>> place(
    PlaceOrderRequest request, {
    required bool hasOptions,
    ApiError? Function(VenueCode? now)? checkVenueCode,
    ApiError? refusal,
  }) async {
    final note = normalizeOrderNote(request.note ?? '');
    if (note != null && !isOrderNoteShort(note)) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'A note can have up to $maxOrderNoteLength characters.',
          fieldErrors: const {'note': 'invalid'},
        ),
      );
    }
    final result = await _orders.place(
      request,
      tokenHash: _hash(request.token),
      note: note,
      hasOptions: hasOptions,
      checkVenueCode: checkVenueCode,
      refusal: refusal,
      check: (items) => _check(request, items),
    );
    if (result case Ok(value: (:final order, isNew: true))) {
      _onPlaced?.call(order);
    }
    return _announced(result).map((placed) => placed.order);
  }

  /// The orders that belong to a guest's tokens.
  Future<OrderListDto> mine(MyOrdersRequest request) =>
      _orders.withTokens(request.tokens.map(_hash).toList());

  /// Every order that staff still have to do something about.
  Future<OrderListDto> open() => _orders.open();

  /// Moves an order on, for the staff member with this [accountId].
  Future<ApiResult<void>> setStatus(
    SetOrderStatusRequest request, {
    required String accountId,
  }) async => _announced(
    await _orders.setStatus(request.id, request.status, accountId: accountId),
  );

  ApiResult<T> _announced<T>(ApiResult<T> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }

  /// Refuses items that the guest cannot have, or not like that or at the price
  /// they saw.
  static ApiError? _check(PlaceOrderRequest request, List<OrderedItem> items) {
    if (items.length != request.items.length ||
        items.any((item) => !item.isAvailable)) {
      return _soldOut;
    }
    final expected = request.expectedTotal;
    final total = items.fold(
      0,
      (sum, item) => sum + item.quantity * item.price.minorUnits,
    );
    return total == expected.minorUnits &&
            items.first.price.currencyCode == expected.currencyCode
        ? null
        : _otherPrice;
  }

  static Uint8List _hash(OrderToken token) => hashSecretToken(token.value);
}

final _soldOut = ApiError(
  code: .conflict,
  message: 'Something in this order is not available any more.',
  fieldErrors: const {'items': 'unavailable'},
);
final _otherPrice = ApiError(
  code: .conflict,
  message: 'The prices have changed.',
  fieldErrors: const {'items': 'price'},
);

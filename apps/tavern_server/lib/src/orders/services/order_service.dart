import 'dart:typed_data';

import 'package:realm_auth/realm_auth.dart'
    show CurrentSession, hashSecretToken;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/order_removal_repository.dart';
import '../repositories/order_repository.dart';

/// Takes orders from guests and from staff, and lets staff move them on.
class OrderService(
  final OrderRepository _orders,
  final OrderRemovalRepository _removals, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,

  /// Called after a new order is stored, but not when a guest's app sends the
  /// same one again. If a staff member took it, the session is theirs.
  final void Function(OrderDto order, CurrentSession? takenBy)? _onPlaced,
}) {
  /// Places an order at the prices that are on the menu now, while [happyHours]
  /// are on. Without [hasOptions], items have no choices and extras. If
  /// [checkVenueCode] is not `null`, it gets the venue's code, and says whether
  /// the guest gave the right one. An order that is new gets [refusal], if there
  /// is one. What is not served when the venue's clock shows [localTime] is
  /// refused too. Without a clock, everything is served.
  Future<ApiResult<OrderDto>> place(
    PlaceOrderRequest request, {
    required bool hasOptions,
    List<HappyHourDto> happyHours = const [],
    DateTime? localTime,
    ApiError? Function(VenueCode? now)? checkVenueCode,
    ApiError? refusal,
  }) => _place(
    request.items,
    place: switch (request) {
      PlaceOrderRequest(:final tableCode?) => ScannedTable(tableCode),
      PlaceOrderRequest(:final pickupName) => Pickup(pickupName!),
    },
    token: request.token,
    note: request.note,
    expectedTotal: request.expectedTotal,
    hasOptions: hasOptions,
    happyHours: happyHours,
    localTime: localTime,
    checkVenueCode: checkVenueCode,
    refusal: refusal,
  );

  /// Orders for guests at a table or for somebody without one, as the staff
  /// member who is signed in as [current]. The rules for guests' own phones do
  /// not count for them, but the menu and its prices do. They can also order what
  /// is not served now, such as for guests who asked just in time.
  Future<ApiResult<OrderDto>> take(
    TakeOrderRequest request, {
    required CurrentSession current,
    required bool hasOptions,
    List<HappyHourDto> happyHours = const [],
  }) => _place(
    request.items,
    place: switch (request) {
      TakeOrderRequest(:final tableId?) => ChosenTable(tableId),
      TakeOrderRequest(:final pickupName) => Pickup(pickupName!),
    },
    token: request.token,
    note: request.note,
    expectedTotal: request.expectedTotal,
    hasOptions: hasOptions,
    happyHours: happyHours,
    takenBy: current,
  );

  Future<ApiResult<OrderDto>> _place(
    List<OrderItemRequest> wanted, {
    required OrderPlace place,
    required OrderToken token,
    required String? note,
    required Money expectedTotal,
    required bool hasOptions,
    List<HappyHourDto> happyHours = const [],
    DateTime? localTime,
    ApiError? Function(VenueCode? now)? checkVenueCode,
    ApiError? refusal,
    CurrentSession? takenBy,
  }) async {
    final cleanNote = normalizeOrderNote(note ?? '');
    if (cleanNote != null && !isOrderNoteShort(cleanNote)) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'A note can have up to $maxOrderNoteLength characters.',
          fieldErrors: const {'note': 'invalid'},
        ),
      );
    }
    final result = await _orders.place(
      wanted,
      place: place,
      takenBy: takenBy?.details.accountId,
      tokenHash: _hash(token),
      note: cleanNote,
      hasOptions: hasOptions,
      happyHours: happyHours,
      localTime: localTime,
      checkVenueCode: checkVenueCode,
      refusal: refusal,
      check: (items) => _check(wanted, items, expected: expectedTotal),
    );
    if (result case Ok(value: (:final order, isNew: true))) {
      _onPlaced?.call(order, takenBy);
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

  /// Takes something off an order, for the staff member with this [accountId].
  Future<ApiResult<void>> removeItem(
    RemoveOrderItemRequest request, {
    required String accountId,
  }) async => _announced(await _removals.remove(request, accountId: accountId));

  ApiResult<T> _announced<T>(ApiResult<T> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }

  /// Refuses items that nobody can have, or not like that or at the [expected]
  /// price.
  static ApiError? _check(
    List<OrderItemRequest> wanted,
    List<OrderedItem> items, {
    required Money expected,
  }) {
    if (items.length != wanted.length ||
        items.any((item) => !item.isAvailable)) {
      return _soldOut;
    }
    if (items.any((item) => !item.isServedNow)) {
      return _notServed;
    }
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
final _notServed = ApiError(
  code: .conflict,
  message: 'Something in this order is not served at this time.',
  fieldErrors: const {'items': 'notServed'},
);
final _otherPrice = ApiError(
  code: .conflict,
  message: 'The prices have changed.',
  fieldErrors: const {'items': 'price'},
);

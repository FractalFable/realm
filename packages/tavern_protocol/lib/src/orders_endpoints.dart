import 'package:realm_protocol/realm_protocol.dart';

import 'orders.dart';

/// `POST /api/v1/orders`: a guest orders to their table, or to take away. Anyone
/// who has the table's code can call this, and anyone at all if the venue has
/// takeaway.
///
/// A `conflict` means that the menu has changed since the guest saw it: fetch it
/// again and show what is different. `forbidden` with `venueCode` in its field
/// errors means that the guest has to give the venue's code: it is `missing`,
/// `wrong`, or, after too many wrong ones, `blocked` for some minutes.
const placeOrder = Endpoint<PlaceOrderRequest, OrderDto>.post(
  '/api/v1/orders',
  requiresAuth: false,
  decodeRequest: PlaceOrderRequest.fromJson,
  encodeRequest: _encodePlace,
  decodeResponse: OrderDto.fromJson,
  encodeResponse: _encodeOrder,
);

/// `POST /api/v1/orders/take`: a staff member orders for guests at a table, also
/// while the venue takes no orders from guests' own phones. For everyone who is
/// signed in.
///
/// A `conflict` means the same as for [placeOrder].
const takeOrder = Endpoint<TakeOrderRequest, OrderDto>.post(
  '/api/v1/orders/take',
  decodeRequest: TakeOrderRequest.fromJson,
  encodeRequest: _encodeTake,
  decodeResponse: OrderDto.fromJson,
  encodeResponse: _encodeOrder,
);

/// `POST /api/v1/orders/mine`: how a guest's own orders are doing. The tokens
/// are in the body to keep them out of access logs.
const getMyOrders = Endpoint<MyOrdersRequest, OrderListDto>.post(
  '/api/v1/orders/mine',
  requiresAuth: false,
  decodeRequest: MyOrdersRequest.fromJson,
  encodeRequest: _encodeMine,
  decodeResponse: OrderListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `GET /api/v1/orders/open`: every order that is neither served nor cancelled.
/// This and all below are for everyone who is signed in.
const getOpenOrders = Endpoint<EmptyPayload, OrderListDto>.get(
  '/api/v1/orders/open',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OrderListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/orders/status`: moves an order on. A `conflict` means that
/// someone else was faster, or, with `payments` in its field errors, that the
/// order cannot be cancelled because guests have already paid for it.
const setOrderStatus = Endpoint<SetOrderStatusRequest, EmptyPayload>.post(
  '/api/v1/orders/status',
  decodeRequest: SetOrderStatusRequest.fromJson,
  encodeRequest: _encodeStatus,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/orders/remove-item`: takes something off an order whose bill is
/// open, so that nobody has to pay for it.
///
/// A `conflict` says why not in its field errors: `items` is `changed` if the
/// order is no longer what the staff member saw, `payments` is `paid` if guests
/// have already paid for it, and `bill` is `closed` if the whole bill is paid.
/// Then a refund is the way.
const removeOrderItem = Endpoint<RemoveOrderItemRequest, EmptyPayload>.post(
  '/api/v1/orders/remove-item',
  decodeRequest: RemoveOrderItemRequest.fromJson,
  encodeRequest: _encodeRemove,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeRemove(RemoveOrderItemRequest value) =>
    value.toJson();

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeTake(TakeOrderRequest request) => request.toJson();
Map<String, Object?> _encodePlace(PlaceOrderRequest value) => value.toJson();

Map<String, Object?> _encodeOrder(OrderDto value) => value.toJson();

Map<String, Object?> _encodeMine(MyOrdersRequest value) => value.toJson();

Map<String, Object?> _encodeList(OrderListDto value) => value.toJson();

Map<String, Object?> _encodeStatus(SetOrderStatusRequest value) =>
    value.toJson();

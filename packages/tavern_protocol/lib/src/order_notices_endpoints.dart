import 'package:realm_protocol/realm_protocol.dart';

import 'order_notices.dart';
import 'orders.dart';
import 'push.dart';

/// `GET /api/v1/orders/notices/key`: the key that a guest's browser needs before
/// it can hear about orders. This and all below are for guests.
const getOrderNoticeKey = Endpoint<EmptyPayload, PushKeyDto>.get(
  '/api/v1/orders/notices/key',
  requiresAuth: false,
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: PushKeyDto.fromJson,
  encodeResponse: _encodeKey,
);

/// `POST /api/v1/orders/notices`: tells this browser when the guest's takeaway
/// orders are ready, or cancelled. Orders at a table and those that are over do
/// not count. Call it again after each new order, and with another language.
///
/// It says nothing about what happened before, so fetch the orders afterwards.
const startOrderNotices = Endpoint<OrderNoticesRequest, EmptyPayload>.post(
  '/api/v1/orders/notices',
  requiresAuth: false,
  decodeRequest: OrderNoticesRequest.fromJson,
  encodeRequest: _encodeStart,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/orders/notices/stop`: says nothing more about these orders.
const stopOrderNotices = Endpoint<MyOrdersRequest, EmptyPayload>.post(
  '/api/v1/orders/notices/stop',
  requiresAuth: false,
  decodeRequest: MyOrdersRequest.fromJson,
  encodeRequest: _encodeStop,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeKey(PushKeyDto value) => value.toJson();

Map<String, Object?> _encodeStart(OrderNoticesRequest value) => value.toJson();

Map<String, Object?> _encodeStop(MyOrdersRequest value) => value.toJson();

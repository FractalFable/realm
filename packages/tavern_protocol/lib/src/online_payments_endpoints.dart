import 'package:realm_protocol/realm_protocol.dart';

import 'online_payments.dart';
import 'orders.dart';

/// `POST /api/v1/online-payments/bill`: what is left to pay at the guest's
/// table. The tokens are in the body to keep them out of access logs.
const getMyBill = Endpoint<MyOrdersRequest, MyBillDto>.post(
  '/api/v1/online-payments/bill',
  requiresAuth: false,
  decodeRequest: MyOrdersRequest.fromJson,
  encodeRequest: _encodeTokens,
  decodeResponse: MyBillDto.fromJson,
  encodeResponse: _encodeBill,
);

/// `POST /api/v1/online-payments/start`: a guest wants to pay on the website.
///
/// A `conflict` means that another amount is due by now, so fetch the bill
/// again. A `serviceUnavailable` means that the provider did not answer or did
/// not accept the payment; no money has moved then.
const startOnlinePayment =
    Endpoint<StartOnlinePaymentRequest, StartedOnlinePaymentDto>.post(
      '/api/v1/online-payments/start',
      requiresAuth: false,
      decodeRequest: StartOnlinePaymentRequest.fromJson,
      encodeRequest: _encodeStart,
      decodeResponse: StartedOnlinePaymentDto.fromJson,
      encodeResponse: _encodeStarted,
    );

Map<String, Object?> _encodeTokens(MyOrdersRequest value) => value.toJson();

Map<String, Object?> _encodeBill(MyBillDto value) => value.toJson();

Map<String, Object?> _encodeStart(StartOnlinePaymentRequest value) =>
    value.toJson();

Map<String, Object?> _encodeStarted(StartedOnlinePaymentDto value) =>
    value.toJson();

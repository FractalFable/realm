import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../guests/guest_limits.dart';
import '../services/online_payment_service.dart';

/// Registers the routes for guests who pay online, and the one that the payment
/// service calls.
void registerOnlinePaymentEndpoints(
  RelicApp app,
  OnlinePaymentService payments, {

  /// Whether guests can pay online now. A payment that has begun goes on also
  /// when they no longer can.
  required bool Function() canStart,
  required bool trustProxy,
}) {
  // Guests on the venue's Wi-Fi share one address. One bill has a limit of its
  // own, and only somebody who has ordered gets as far as the payment service.
  final perAddress = RateLimiter(
    maxRequests: paymentsPerAddress,
    trustProxy: trustProxy,
  );
  // All of the service's calls come from a few addresses.
  final notifications = RateLimiter(
    maxRequests: paymentNoticesPerAddress,
    trustProxy: trustProxy,
  );
  final reads = RateLimiter(
    maxRequests: billReadsPerAddress,
    trustProxy: trustProxy,
  );
  // Guests know the id of their own payment, and every call asks the service.
  final perTransaction = RateLimiter(maxRequests: 10);
  app
    ..handle(
      getMyBill,
      (_, body) async => Ok(await payments.myBill(body)),
      limiter: reads,
      maxBodyBytes: 2 * 1024,
    )
    ..handle(
      startOnlinePayment,
      (_, body) => canStart() ? payments.start(body) : Err(_off),
      limiter: perAddress,
      maxBodyBytes: 4 * 1024,
    )
    // Besteron sends a GET without a body or a signature.
    ..get(OnlinePaymentService.notificationPath, (request) async {
      if (!notifications.allow(request)) {
        return jsonError(429, 'rateLimited', 'Too many requests.');
      }
      try {
        final id = request.url.queryParameters['transactionId'] ?? '';
        if (!_transactionId.hasMatch(id)) {
          return _received; // Such as news about a refund.
        }
        if (!perTransaction.allowKey(id.toLowerCase())) {
          return jsonError(429, 'rateLimited', 'Too many requests.');
        }
        return await payments.notified(id)
            ? _received
            : jsonError(503, 'serviceUnavailable', 'Try again later.');
      } on Object catch (e) {
        stderr.writeln(
          '${OnlinePaymentService.notificationPath}: ${e.runtimeType}',
        );
        return jsonError(500, 'internalError', 'Something went wrong.');
      }
    });
}

final _off = ApiError(
  code: .notFound,
  message: 'Guests cannot pay online here.',
);

final _transactionId = RegExp(r'^[A-Za-z0-9-]{1,100}$');

Response get _received => jsonOk(const {'received': true});

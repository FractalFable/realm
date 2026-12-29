import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../guests/guest_limits.dart';
import '../../takeaway/services/takeaway_service.dart';
import '../../venue_code/services/venue_code_gate.dart';
import '../services/order_service.dart';

/// Registers the routes for orders. Guests place them while they [canPlace],
/// also without a table while [takeaway] allows it, with the venue's code at a
/// table while there is a [venueCodeGate], with choices and extras while the
/// venue [hasOptions], at the prices of the [happyHours] that are on, if it is
/// served at the venue's [localTime], and look at their own at any time. Everyone who works here takes orders for guests,
/// sees them all, moves them on, and takes off what was a mistake.
void registerOrderEndpoints(
  RelicApp app,
  OrderService orders,
  AuthService auth, {
  required bool Function() canPlace,
  required TakeawayService? Function() takeaway,
  required VenueCodeGate? Function() venueCodeGate,
  required bool Function() hasOptions,
  required Future<List<HappyHourDto>> Function() happyHours,
  required Future<DateTime?> Function() localTime,
  required RateLimiter reads,
  required bool trustProxy,
}) {
  // Guests on the venue's Wi-Fi share one address, so a single table has a
  // limit of its own. It also holds back someone with a photo of the code.
  final perAddress = RateLimiter(
    maxRequests: ordersPerAddress,
    trustProxy: trustProxy,
  );
  final perTable = RateLimiter(maxRequests: 20);
  // For takeaway, there is no code that somebody would need first.
  final perCollector = RateLimiter(maxRequests: 10, trustProxy: trustProxy);
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handle(placeOrder, (request, body) async {
      final code = body.tableCode;
      final isAllowed = code == null
          ? perCollector.allow(request)
          : perTable.allowKey(code.value);
      final gate = venueCodeGate();
      return isAllowed
          ? await orders.place(
              body,
              hasOptions: hasOptions(),
              happyHours: await happyHours(),
              localTime: await localTime(),
              // Not at once, because this can be an order that is already
              // here, whose answer got lost before it was turned off.
              refusal: !canPlace()
                  ? _off
                  : code != null
                  ? null
                  : await switch (takeaway()) {
                      null => _noTakeaway,
                      final takeaway => takeaway.refusal(),
                    },
              checkVenueCode: gate == null || code == null
                  ? null
                  : (now) => gate.check(
                      request,
                      code,
                      given: body.venueCode,
                      now: now,
                    ),
            )
          : Err(_tooMany);
    }, limiter: perAddress)
    ..handleAs(
      takeOrder,
      anyone,
      (_, current, body) async => await orders.take(
        body,
        current: current,
        hasOptions: hasOptions(),
        happyHours: await happyHours(),
      ),
    )
    ..handle(
      getMyOrders,
      (_, body) async => Ok(await orders.mine(body)),
      limiter: reads,
      maxBodyBytes: 2 * 1024,
    )
    ..handleAs(
      getOpenOrders,
      // The board asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await orders.open()),
    )
    ..handleAs(
      setOrderStatus,
      anyone,
      (_, current, body) async => (await orders.setStatus(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      removeOrderItem,
      anyone,
      (_, current, body) async => (await orders.removeItem(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    );
}

final _off = ApiError(
  code: .forbidden,
  message: 'This venue takes no orders here.',
  fieldErrors: const {'ordering': 'off'},
);
final _noTakeaway = ApiError(
  code: .forbidden,
  message: 'This venue takes no orders without a table.',
  fieldErrors: const {'takeaway': 'off'},
);
final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many orders from here. Try again in a minute.',
);

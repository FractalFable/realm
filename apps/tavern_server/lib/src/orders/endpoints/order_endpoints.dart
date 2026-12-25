import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../takeaway/services/takeaway_service.dart';
import '../../venue_code/services/venue_code_gate.dart';
import '../services/order_service.dart';

/// Registers the routes for orders. Guests place them if [canPlace], also
/// without a table while [takeaway] allows it, with the venue's code at a table
/// if there is a [venueCodeGate], with choices and extras if the venue
/// [hasOptions], and look at their own. Everyone who works here sees them all
/// and moves them on.
void registerOrderEndpoints(
  RelicApp app,
  OrderService orders,
  AuthService auth, {
  required bool canPlace,
  required TakeawayService? takeaway,
  required VenueCodeGate? venueCodeGate,
  required bool hasOptions,
  required RateLimiter reads,
  required bool trustProxy,
}) {
  // Guests on the venue's Wi-Fi share one address, so a single table has a
  // limit of its own. It also holds back someone with a photo of the code.
  final perAddress = RateLimiter(maxRequests: 120, trustProxy: trustProxy);
  final perTable = RateLimiter(maxRequests: 20);
  // For takeaway, there is no code that somebody would need first.
  final perCollector = RateLimiter(maxRequests: 10, trustProxy: trustProxy);
  final anyone = SessionAuthenticator.anyone(auth);
  if (canPlace) {
    app.handle(placeOrder, (request, body) async {
      final code = body.tableCode;
      if (code == null && takeaway == null) {
        return Err(_noTakeaway);
      }
      final isAllowed = code == null
          ? perCollector.allow(request)
          : perTable.allowKey(code.value);
      return isAllowed
          ? await orders.place(
              body,
              hasOptions: hasOptions,
              refusal: code == null ? await takeaway!.refusal() : null,
              checkVenueCode: venueCodeGate == null || code == null
                  ? null
                  : (now) => venueCodeGate.check(
                      request,
                      code,
                      given: body.venueCode,
                      now: now,
                    ),
            )
          : Err(_tooMany);
    }, limiter: perAddress);
  }
  app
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
    );
}

final _noTakeaway = ApiError(
  code: .forbidden,
  message: 'This venue takes no orders without a table.',
  fieldErrors: const {'takeaway': 'off'},
);
final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many orders from here. Try again in a minute.',
);

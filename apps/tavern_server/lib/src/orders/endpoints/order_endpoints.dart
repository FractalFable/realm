import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/order_service.dart';

/// Registers the routes for orders. Guests place them if [canPlace], with
/// choices and extras if the venue [hasOptions], and look at their own. Everyone who works here sees them all and moves them on.
void registerOrderEndpoints(
  RelicApp app,
  OrderService orders,
  AuthService auth, {
  required bool canPlace,
  required bool hasOptions,
  required RateLimiter reads,
  required bool trustProxy,
}) {
  // Guests on the venue's Wi-Fi share one address, so a single table has a
  // limit of its own. It also holds back someone with a photo of the code.
  final perAddress = RateLimiter(maxRequests: 120, trustProxy: trustProxy);
  final perTable = RateLimiter(maxRequests: 20);
  final anyone = SessionAuthenticator.anyone(auth);
  if (canPlace) {
    app.handle(
      placeOrder,
      (_, body) async => switch (body.tableCode) {
        null => Err(_noTakeaway),
        final code when perTable.allowKey(code.value) => await orders.place(
          body,
          hasOptions: hasOptions,
        ),
        _ => Err(_tooMany),
      },
      limiter: perAddress,
    );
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
  fieldErrors: const {'pickupName': 'off'},
);
final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many orders from this table. Try again in a minute.',
);

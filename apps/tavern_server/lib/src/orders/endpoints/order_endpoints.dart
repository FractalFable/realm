import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../takeaway/services/takeaway_service.dart';
import '../services/order_service.dart';

/// Registers the routes for orders. Guests place them if [canPlace], also
/// without a table while [takeaway] allows it, with the venue's code if they
/// [needVenueCode] at a table, with choices and extras if the venue
/// [hasOptions], and look at their own. Everyone who works here sees them all
/// and moves them on.
void registerOrderEndpoints(
  RelicApp app,
  OrderService orders,
  AuthService auth, {
  required bool canPlace,
  required TakeawayService? takeaway,
  required bool needVenueCode,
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
  // The venue's code is short, so nobody may try many. Only wrong ones count, and
  // for each address on its own, or somebody far away could keep a table from
  // ordering.
  final wrongCodes = RateLimiter(
    maxRequests: 10,
    window: const Duration(minutes: 10),
    trustProxy: trustProxy,
  );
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
              checkVenueCode: needVenueCode && code != null
                  ? (now) => _checkVenueCode(
                      body.venueCode,
                      now,
                      wrongCodes,
                      '${code.value} ${wrongCodes.clientKey(request)}',
                    )
                  : null,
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

/// Says why a guest at a table cannot order with the code they have [given],
/// while the right one is [now]. Counts the wrong ones for [key].
ApiError? _checkVenueCode(
  VenueCode? given,
  VenueCode? now,
  RateLimiter wrongCodes,
  String key,
) {
  if (given == null) {
    return _noVenueCode;
  }
  if (!wrongCodes.hasRoom(key)) {
    return _tooManyCodes; // Also for the right one, or guessing would go on.
  }
  if (given == now) {
    return null;
  }
  wrongCodes.allowKey(key);
  return _wrongVenueCode;
}

final _noVenueCode = ApiError(
  code: .forbidden,
  message: 'To order, enter the code that is on display in the venue.',
  fieldErrors: const {'venueCode': 'missing'},
);
final _wrongVenueCode = ApiError(
  code: .forbidden,
  message: 'This is not the code of the venue, or not any more.',
  fieldErrors: const {'venueCode': 'wrong'},
);
final _tooManyCodes = ApiError(
  code: .forbidden,
  message: 'Too many wrong codes. Try again in ten minutes.',
  fieldErrors: const {'venueCode': 'blocked'},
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

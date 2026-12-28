import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../guests/guest_limits.dart';
import '../services/order_notice_service.dart';

/// Registers the routes with which guests hear about their takeaway orders. They
/// stay while takeaway is off, because orders that are there go on.
void registerOrderNoticeEndpoints(
  RelicApp app,
  OrderNoticeService notices, {
  required RateLimiter reads,
  required bool trustProxy,
}) {
  final writes = RateLimiter(
    maxRequests: ordersPerAddress,
    trustProxy: trustProxy,
  );
  app
    ..handle(
      getOrderNoticeKey,
      (_, _) async => Ok(await notices.key()),
      limiter: reads,
    )
    ..handle(
      startOrderNotices,
      (_, body) async =>
          (await notices.start(body)).map((_) => const EmptyPayload()),
      limiter: writes,
      maxBodyBytes: 8 * 1024,
    )
    ..handle(
      stopOrderNotices,
      (_, body) async {
        await notices.stop(body);
        return const Ok(EmptyPayload());
      },
      limiter: writes,
      maxBodyBytes: 2 * 1024,
    );
}

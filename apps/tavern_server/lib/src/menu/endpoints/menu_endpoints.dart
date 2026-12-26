import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_repository.dart';

/// Registers the public menu routes. While the venue does not have
/// options ([hasOptions]), guests and staff see a menu without them. It has the
/// prices of the [happyHours] that are on.
void registerMenuEndpoints(
  RelicApp app,
  MenuRepository menu, {
  required bool Function() hasOptions,
  required Future<List<HappyHourDto>> Function() happyHours,
  required RateLimiter limiter,
}) {
  app.handle(getMenu, (_, _) async {
    final all = (await menu.load()).during(await happyHours());
    return Ok(hasOptions() ? all : all.withoutOptions());
  }, limiter: limiter);
}

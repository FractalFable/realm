import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_repository.dart';

/// Registers the public menu routes. Without [hasOptions], guests and staff see
/// a menu without choices and extras.
void registerMenuEndpoints(
  RelicApp app,
  MenuRepository menu, {
  required bool hasOptions,
  required RateLimiter limiter,
}) {
  app.handle(getMenu, (_, _) async {
    final all = await menu.load();
    return Ok(hasOptions ? all : all.withoutOptions());
  }, limiter: limiter);
}

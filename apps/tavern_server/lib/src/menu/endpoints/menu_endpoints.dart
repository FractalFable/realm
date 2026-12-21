import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_repository.dart';

/// Registers the public menu routes.
void registerMenuEndpoints(
  RelicApp app,
  MenuRepository menu, {
  required RateLimiter limiter,
}) {
  app.handle(getMenu, (_, _) async => Ok(await menu.load()), limiter: limiter);
}

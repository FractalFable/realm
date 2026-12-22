import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart';
import 'package:tavern_core/tavern_core.dart';

import 'src/menu/endpoints/menu_endpoints.dart';
import 'src/menu/repositories/menu_repository.dart';

export 'src/db/tavern_database.dart';
export 'src/menu/repositories/menu_repository.dart';
export 'src/menu/repositories/postgres_menu_repository.dart';

/// Creates the Tavern [RelicApp] router using [bootstrap] for runtime venue
/// branding and capability flags, and [menu] for what guests can order.
///
/// Set [trustProxy] when a reverse proxy sits in front, so rate limits count
/// guests and not the proxy.
RelicApp createTavernServerApp(
  VenueBootstrap bootstrap, {
  MenuRepository? menu,
  bool trustProxy = false,
}) => createRealmApp(
  RealmServerSpec(
    serviceName: 'tavern_server',
    bootstrapPayload: bootstrap.toJson,
  ),
  configureRoutes: (app) {
    app.get(
      '/api/v1/tavern/status',
      (_) => jsonOk({
        'app': 'tavern',
        'onlineOrderingEnabled': bootstrap.capabilities.onlineOrderingEnabled,
        'paymentsEnabled': bootstrap.capabilities.paymentsEnabled,
        'aiAssistantEnabled': bootstrap.capabilities.aiAssistantEnabled,
      }),
    );
    registerMenuEndpoints(
      app,
      menu ?? InMemoryMenuRepository(),
      // Guests on the venue's Wi-Fi share one address, so leave room for all.
      limiter: RateLimiter(maxRequests: 600, trustProxy: trustProxy),
    );
  },
);

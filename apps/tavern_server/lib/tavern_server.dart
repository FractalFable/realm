import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'src/menu/endpoints/menu_edit_endpoints.dart';
import 'src/menu/endpoints/menu_endpoints.dart';
import 'src/menu/repositories/menu_repository.dart';
import 'src/menu/services/menu_edit_service.dart';
import 'src/orders/endpoints/order_endpoints.dart';
import 'src/orders/services/order_service.dart';
import 'src/shifts/endpoints/shift_endpoints.dart';
import 'src/shifts/services/shift_service.dart';
import 'src/staff/endpoints/staff_endpoints.dart';
import 'src/staff/services/staff_service.dart';
import 'src/tables/endpoints/table_endpoints.dart';
import 'src/tables/services/table_service.dart';
import 'src/venue/endpoints/venue_endpoints.dart';
import 'src/venue/repositories/venue_repository.dart';

export 'src/db/tavern_database.dart';
export 'src/menu/repositories/menu_edit_repository.dart';
export 'src/menu/repositories/menu_repository.dart';
export 'src/menu/repositories/postgres_menu_repository.dart';
export 'src/menu/services/menu_edit_service.dart';
export 'src/orders/repositories/order_repository.dart';
export 'src/orders/services/order_service.dart';
export 'src/shifts/repositories/shift_repository.dart';
export 'src/shifts/services/shift_service.dart';
export 'src/staff/repositories/staff_repository.dart';
export 'src/staff/services/staff_service.dart';
export 'src/tables/repositories/table_repository.dart';
export 'src/tables/services/table_service.dart';
export 'src/venue/repositories/postgres_venue_repository.dart';
export 'src/venue/repositories/venue_repository.dart';

/// Creates the Tavern [RelicApp] router, serving [venue] and [menu].
///
/// Staff can sign in only with [staff], which needs a database, and can then
/// change the menu with [menuEditing], the [tables], and the [shifts].
/// Guests can place [orders] if [capabilities] has online ordering turned on.
/// Their screens hear about changes through [live].
/// [capabilities] says which optional features are on. Set [trustProxy] when a
/// reverse proxy sits in front, so rate limits count guests and not the proxy.
RelicApp createTavernServerApp({
  VenueRepository? venue,
  MenuRepository? menu,
  StaffService? staff,
  MenuEditService? menuEditing,
  TableService? tables,
  OrderService? orders,
  ShiftService? shifts,
  LiveHub? live,
  VenueCapabilities capabilities = const VenueCapabilities(),
  bool trustProxy = false,
}) {
  final venues = venue ?? InMemoryVenueRepository();
  // Guests on the venue's Wi-Fi share one address, so leave room for all.
  RateLimiter reads() => RateLimiter(maxRequests: 600, trustProxy: trustProxy);
  return createRealmApp(
    RealmServerSpec(
      serviceName: 'tavern_server',
      bootstrapPayload: () async => getVenueBootstrap.encodeResponse(
        VenueBootstrap(
          branding: (await venues.load()).branding,
          capabilities: capabilities,
        ),
      ),
      bootstrapLimiter: reads(),
    ),
    configureRoutes: (app) {
      app.get(
        '/api/v1/tavern/status',
        (_) => jsonOk({
          'app': 'tavern',
          'onlineOrderingEnabled': capabilities.onlineOrderingEnabled,
          'paymentsEnabled': capabilities.paymentsEnabled,
          'aiAssistantEnabled': capabilities.aiAssistantEnabled,
        }),
      );
      registerVenueEndpoints(app, venues, limiter: reads());
      registerMenuEndpoints(
        app,
        menu ?? InMemoryMenuRepository(),
        limiter: reads(),
      );
      if (staff != null) {
        registerAuthEndpoints(app, staff.auth, trustProxy: trustProxy);
        registerStaffEndpoints(app, staff);
        if (menuEditing != null) {
          registerMenuEditEndpoints(app, menuEditing, staff.auth);
        }
        if (tables != null) {
          registerTableEndpoints(app, tables, staff.auth, limiter: reads());
        }
        if (shifts != null) {
          registerShiftEndpoints(app, shifts, staff.auth);
        }
        if (live != null) {
          app.serveLive(
            liveUpdatesPath,
            live,
            SessionAuthenticator.inBackground(staff.auth),
          );
        }
        if (orders != null) {
          registerOrderEndpoints(
            app,
            orders,
            staff.auth,
            canPlace: capabilities.onlineOrderingEnabled,
            reads: reads(),
            trustProxy: trustProxy,
          );
        }
      } else {
        // The staff app then shows its sign-in form, which says what is missing.
        app.handleSignIn(
          resumeSession,
          (_, _) => const Ok(Reply(ResumedSessionDto(null))),
        );
      }
    },
  );
}

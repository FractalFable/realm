import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'src/activity/endpoints/activity_endpoints.dart';
import 'src/activity/repositories/activity_repository.dart';
import 'src/assistant/endpoints/assistant_endpoints.dart';
import 'src/assistant/services/assistant_service.dart';
import 'src/bills/endpoints/bill_endpoints.dart';
import 'src/bills/services/bill_service.dart';
import 'src/calls/endpoints/table_call_endpoints.dart';
import 'src/calls/services/table_call_service.dart';
import 'src/cash_reports/endpoints/cash_report_endpoints.dart';
import 'src/cash_reports/services/cash_report_service.dart';
import 'src/checklists/endpoints/checklist_endpoints.dart';
import 'src/checklists/services/checklist_service.dart';
import 'src/events/endpoints/event_endpoints.dart';
import 'src/events/services/event_service.dart';
import 'src/features/endpoints/feature_endpoints.dart';
import 'src/features/only_while.dart';
import 'src/features/services/feature_service.dart';
import 'src/fiscal/endpoints/fiscal_endpoints.dart';
import 'src/fiscal/services/fiscal_service.dart';
import 'src/guests/guest_limits.dart';
import 'src/happy_hours/endpoints/happy_hour_endpoints.dart';
import 'src/happy_hours/services/happy_hour_service.dart';
import 'src/health/endpoints/server_health_endpoints.dart';
import 'src/health/services/server_health_service.dart';
import 'src/integrations/endpoints/integration_endpoints.dart';
import 'src/integrations/services/integration_service.dart';
import 'src/menu/endpoints/menu_edit_endpoints.dart';
import 'src/menu/endpoints/menu_endpoints.dart';
import 'src/menu/repositories/menu_repository.dart';
import 'src/menu/services/menu_edit_service.dart';
import 'src/orders/endpoints/order_endpoints.dart';
import 'src/orders/services/order_service.dart';
import 'src/payments/endpoints/online_payment_endpoints.dart';
import 'src/payments/services/online_payment_service.dart';
import 'src/push/endpoints/order_notice_endpoints.dart';
import 'src/push/endpoints/push_endpoints.dart';
import 'src/push/services/order_notice_service.dart';
import 'src/push/services/push_service.dart';
import 'src/recipes/endpoints/recipe_endpoints.dart';
import 'src/recipes/services/recipe_service.dart';
import 'src/reservations/endpoints/reservation_endpoints.dart';
import 'src/reservations/services/reservation_service.dart';
import 'src/shifts/endpoints/shift_endpoints.dart';
import 'src/shifts/services/shift_service.dart';
import 'src/songs/endpoints/song_endpoints.dart';
import 'src/songs/services/song_service.dart';
import 'src/staff/endpoints/staff_endpoints.dart';
import 'src/staff/services/staff_service.dart';
import 'src/statistics/endpoints/statistics_endpoints.dart';
import 'src/statistics/repositories/statistics_repository.dart';
import 'src/statistics/services/till_statistics_service.dart';
import 'src/stock/endpoints/stock_endpoints.dart';
import 'src/stock/services/stock_service.dart';
import 'src/tables/endpoints/table_endpoints.dart';
import 'src/tables/services/table_service.dart';
import 'src/takeaway/endpoints/takeaway_endpoints.dart';
import 'src/takeaway/services/takeaway_service.dart';
import 'src/tickets/endpoints/ticket_endpoints.dart';
import 'src/tickets/services/ticket_service.dart';
import 'src/trivia/endpoints/trivia_endpoints.dart';
import 'src/trivia/services/trivia_service.dart';
import 'src/venue/endpoints/branding_endpoints.dart';
import 'src/venue/endpoints/venue_endpoints.dart';
import 'src/venue/repositories/venue_repository.dart';
import 'src/venue/services/branding_service.dart';
import 'src/venue/services/opening_hours_service.dart';
import 'src/venue_code/endpoints/venue_code_endpoints.dart';
import 'src/venue_code/services/venue_code_gate.dart';
import 'src/venue_code/services/venue_code_service.dart';
import 'src/weather/endpoints/weather_endpoints.dart';
import 'src/weather/services/weather_service.dart';

export 'src/activity/repositories/activity_repository.dart';
export 'src/assistant/lookups/assistant_lookups.dart';
export 'src/assistant/services/assistant_service.dart';
export 'src/assistant/services/assistant_tools.dart';
export 'src/bills/repositories/bill_discount_repository.dart';
export 'src/bills/repositories/bill_move_repository.dart';
export 'src/bills/repositories/bill_repository.dart';
export 'src/bills/repositories/payment_undo_repository.dart';
export 'src/bills/services/bill_service.dart';
export 'src/calls/repositories/table_call_repository.dart';
export 'src/calls/services/table_call_service.dart';
export 'src/cash_reports/repositories/cash_report_repository.dart';
export 'src/cash_reports/services/cash_report_service.dart';
export 'src/checklists/repositories/checklist_repository.dart';
export 'src/checklists/services/checklist_service.dart';
export 'src/db/tavern_database.dart';
export 'src/db/venue_clock.dart';
export 'src/events/repositories/event_repository.dart';
export 'src/events/services/event_service.dart';
export 'src/events/services/jpeg.dart';
export 'src/features/services/feature_service.dart';
export 'src/fiscal/eblagajna/eblagajna_client.dart';
export 'src/fiscal/eblagajna/eblagajna_provider.dart';
export 'src/fiscal/eblagajna/eblagajna_reports.dart';
export 'src/fiscal/eblagajna/eblagajna_till.dart';
export 'src/fiscal/fiscal_receipt.dart';
export 'src/fiscal/pos_fiscal_provider.dart';
export 'src/fiscal/repositories/fiscal_queue_repository.dart';
export 'src/fiscal/repositories/fiscal_repository.dart';
export 'src/fiscal/sales/till_reports.dart';
export 'src/fiscal/sales/till_sales_repository.dart';
export 'src/fiscal/sales/till_sales_worker.dart';
export 'src/fiscal/services/fiscal_service.dart';
export 'src/fiscal/services/fiscal_worker.dart';
export 'src/happy_hours/repositories/happy_hour_repository.dart';
export 'src/happy_hours/services/happy_hour_service.dart';
export 'src/health/repositories/server_health_repository.dart';
export 'src/health/service_watch.dart';
export 'src/health/services/server_health_service.dart';
export 'src/integrations/integration_settings.dart';
export 'src/integrations/services/integration_service.dart';
export 'src/menu/repositories/menu_edit_repository.dart';
export 'src/menu/repositories/menu_repository.dart';
export 'src/menu/repositories/postgres_menu_repository.dart';
export 'src/menu/services/menu_edit_service.dart';
export 'src/messages/email_senders.dart';
export 'src/messages/message_key.dart';
export 'src/messages/message_sender.dart';
export 'src/messages/message_service.dart';
export 'src/messages/sms_senders.dart';
export 'src/orders/repositories/order_removal_repository.dart';
export 'src/orders/repositories/order_repository.dart';
export 'src/orders/services/order_service.dart';
export 'src/payments/besteron.dart';
export 'src/payments/payment_provider.dart';
export 'src/payments/repositories/online_payment_repository.dart';
export 'src/payments/services/online_payment_service.dart';
export 'src/push/repositories/order_notice_repository.dart';
export 'src/push/repositories/push_repository.dart';
export 'src/push/services/order_notice_service.dart';
export 'src/push/services/push_service.dart';
export 'src/recipes/repositories/recipe_repository.dart';
export 'src/recipes/services/recipe_service.dart';
export 'src/reservations/repositories/reservation_repository.dart';
export 'src/reservations/services/reservation_days.dart';
export 'src/reservations/services/reservation_message_texts.dart';
export 'src/reservations/services/reservation_messenger.dart';
export 'src/reservations/services/reservation_service.dart';
export 'src/shifts/repositories/shift_repository.dart';
export 'src/shifts/services/shift_service.dart';
export 'src/songs/repositories/song_repository.dart';
export 'src/songs/services/song_service.dart';
export 'src/staff/repositories/staff_repository.dart';
export 'src/staff/services/staff_service.dart';
export 'src/statistics/repositories/statistics_repository.dart';
export 'src/statistics/repositories/till_statistics_repository.dart';
export 'src/statistics/services/till_statistics_service.dart';
export 'src/stock/repositories/stock_repository.dart';
export 'src/stock/services/stock_service.dart';
export 'src/tables/repositories/table_repository.dart';
export 'src/tables/services/table_service.dart';
export 'src/takeaway/repositories/takeaway_repository.dart';
export 'src/takeaway/services/takeaway_service.dart';
export 'src/tickets/repositories/ticket_repository.dart';
export 'src/tickets/services/ticket_service.dart';
export 'src/trivia/repositories/trivia_game_repository.dart';
export 'src/trivia/repositories/trivia_question_repository.dart'
    hide readAnswers, readText;
export 'src/trivia/services/trivia_service.dart';
export 'src/venue/repositories/postgres_venue_repository.dart';
export 'src/venue/repositories/venue_repository.dart';
export 'src/venue/services/branding_service.dart';
export 'src/venue/services/opening_hours_service.dart';
export 'src/venue/services/png.dart';
export 'src/venue_code/repositories/venue_code_repository.dart';
export 'src/venue_code/services/venue_code_service.dart';
export 'src/weather/arso.dart';
export 'src/weather/met_norway.dart';
export 'src/weather/services/weather_service.dart';
export 'src/weather/weather_provider.dart';

/// Creates the Tavern [RelicApp] router, serving [venue] and [menu].
///
/// Staff can sign in only with [staff], which needs a database, and can then
/// change the [branding], the [openingHours], the menu with [menuEditing], the
/// [happyHours] in which it costs less, the [tables], the [shifts], the
/// [recipes], and the API keys in [integrations].
/// Guests can place [orders] if [capabilities] has online ordering turned on,
/// and staff take payments for their [bills] and move them to other tables.
/// With [takeaway], guests also order without a table, if [capabilities] has it
/// turned on.
/// They tick off what they have to do in the [checklists].
/// At the end of a shift they count what they took in [cashReports].
/// With online ordering, guests can also send [calls] to the staff, and make
/// [onlinePayments] once the venue has a key for that.
/// The venue's till makes receipts for paid bills, which staff follow in
/// [fiscal].
/// The bar and the kitchen see their part of the orders in [tickets].
/// Their screens hear about changes through [live], and their phones about new
/// orders and calls through [push]. Guests hear through [orderNotices] that a
/// takeaway order is ready.
/// Admins publish [events] and photos, if [capabilities] has them turned on.
/// Tables play against each other in the quiz of [trivia], if that is on too.
/// Admins see in [activity] who gave discounts, removed something, gave money
/// back, or changed the menu, the settings or staff accounts. They see in [statistics] how much the venue sells, and in [tillStatistics]
/// what went through its till, with or without Tavern.
/// Orders take from the [stock], if the venue counts any. Staff can ask the
/// [assistant] once the venue has a key for a language model, and see the
/// [weather] that is coming.
/// With [venueCode], guests at a table need the code that they can read in the
/// venue, if [capabilities] has it turned on.
/// Guests anywhere can ask for a table with [reservations], if [capabilities] has
/// them turned on. Those that are there already go on also while it is off.
/// Guests at a table can ask for [songs], if [capabilities] has them turned on.
/// Admins see in [health] whether all of this is working, and turn parts of it
/// on and off in [features].
/// [capabilities] says which optional features are on now. The answer can change
/// while the server runs: what is off then answers with 404. [localTime] is what
/// the venue's clock shows, as if that were UTC, and `null` as long as nobody has
/// said in which time zone it is. Set [trustProxy] when a
/// reverse proxy sits in front, so rate limits count guests and not the proxy.
RelicApp createTavernServerApp({
  VenueRepository? venue,
  MenuRepository? menu,
  StaffService? staff,
  BrandingService? branding,
  OpeningHoursService? openingHours,
  MenuEditService? menuEditing,
  HappyHourService? happyHours,
  TableService? tables,
  OrderService? orders,
  TicketService? tickets,
  BillService? bills,
  CashReportService? cashReports,
  ShiftService? shifts,
  RecipeService? recipes,
  ChecklistService? checklists,
  EventService? events,
  TriviaService? trivia,
  IntegrationService? integrations,
  FiscalService? fiscal,
  TableCallService? calls,
  StatisticsRepository? statistics,
  ActivityRepository? activity,
  TillStatisticsService? tillStatistics,
  StockService? stock,
  OnlinePaymentService? onlinePayments,
  AssistantService? assistant,
  WeatherService? Function()? weather,
  LiveHub? live,
  PushService? push,
  OrderNoticeService? orderNotices,
  VenueCodeService? venueCode,
  TakeawayService? takeaway,
  SongService? songs,
  ReservationService? reservations,
  ServerHealthService? health,
  FeatureService? features,
  VenueCapabilities Function() capabilities = VenueCapabilities.new,
  Future<DateTime?> Function()? localTime,
  bool trustProxy = false,
}) {
  final venues = venue ?? InMemoryVenueRepository();
  // Guests on the venue's Wi-Fi share one address, so leave room for all.
  RateLimiter reads() =>
      RateLimiter(maxRequests: readsPerAddress, trustProxy: trustProxy);
  bool canOrder() => capabilities().onlineOrderingEnabled;
  bool hasOptions() => capabilities().itemOptionsEnabled;
  Future<List<HappyHourDto>> happyHoursNow() async =>
      await happyHours?.now() ?? const [];
  Future<DateTime?> venueTime() async => await localTime?.call();
  TakeawayService? collecting() =>
      canOrder() && capabilities().takeawayEnabled ? takeaway : null;
  // One for as long as the server runs, so that turning the code off and on
  // forgives nobody.
  final codeGate = VenueCodeGate(trustProxy: trustProxy);
  VenueCodeGate? venueCodeGate() =>
      capabilities().venueCodeEnabled ? codeGate : null;
  bool canReserve() => capabilities().reservationsEnabled;
  final askable = staff == null ? null : assistant;
  Future<VenueCapabilities> currentCapabilities() async {
    final canPayOnline = await onlinePayments?.isAvailable();
    final canAsk = await askable?.isAvailable();
    // Last, so that all of it is from the same moment.
    return capabilities().copyWith(
      paymentsEnabled: canOrder() ? canPayOnline : null,
      aiAssistantEnabled: canAsk,
      weatherEnabled: staff != null && weather?.call() != null,
      takeawayEnabled: staff != null && collecting() != null,
      reservationsEnabled:
          staff != null && reservations != null && canReserve(),
    );
  }

  return createRealmApp(
    RealmServerSpec(
      serviceName: 'tavern_server',
      bootstrapPayload: () async {
        final Venue(:branding, :logoId) = await venues.load();
        return getVenueBootstrap.encodeResponse(
          VenueBootstrap(
            branding: branding,
            capabilities: await currentCapabilities(),
            logoPath: logoId == null ? null : logoPath(logoId),
          ),
        );
      },
      bootstrapLimiter: reads(),
    ),
    configureRoutes: (app) {
      final statusReads = reads();
      app.get(
        '/api/v1/tavern/status',
        (request) async => statusReads.allow(request)
            ? jsonOk({
                'app': 'tavern',
                ...(await currentCapabilities()).toJson(),
              })
            : jsonError(429, 'rateLimited', 'Too many requests.'),
      );
      registerVenueEndpoints(app, venues, limiter: reads());
      app.serveManifest('/api/v1/staff/manifest.json', () async {
        final Venue(branding: look, :logoId) = await venues.load();
        final side = logoId == null ? null : await branding?.iconSide(logoId);
        return WebAppManifest(
          name: look.name,
          path: '/staff/',
          icon: side == null ? null : (path: logoPath(logoId!), side: side),
        );
      }, limiter: reads());
      registerMenuEndpoints(
        app,
        menu ?? InMemoryMenuRepository(),
        hasOptions: hasOptions,
        happyHours: happyHoursNow,
        localTime: venueTime,
        limiter: reads(),
      );
      if (onlinePayments != null) {
        registerOnlinePaymentEndpoints(
          app,
          onlinePayments,
          canStart: canOrder,
          trustProxy: trustProxy,
        );
      }
      if (staff != null) {
        registerAuthEndpoints(app, staff.auth, trustProxy: trustProxy);
        registerStaffEndpoints(app, staff);
        if (branding != null) {
          registerBrandingEndpoints(
            app,
            branding,
            staff.auth,
            logoReads: reads(),
          );
        }
        if (openingHours != null) {
          registerOpeningHoursEndpoints(app, openingHours, staff.auth);
        }
        if (menuEditing != null) {
          registerMenuEditEndpoints(
            app,
            menuEditing,
            staff.auth,
            hasOptions: hasOptions,
            localTime: venueTime,
          );
        }
        if (happyHours != null) {
          registerHappyHourEndpoints(app, happyHours, staff.auth);
        }
        if (tables != null) {
          registerTableEndpoints(app, tables, staff.auth, limiter: reads());
        }
        if (shifts != null) {
          registerShiftEndpoints(app, shifts, staff.auth);
        }
        if (recipes != null) {
          registerRecipeEndpoints(app, recipes, staff.auth);
        }
        if (checklists != null) {
          registerChecklistEndpoints(app, checklists, staff.auth);
        }
        if (events != null) {
          for (final path in const [
            '/api/v1/events',
            '/api/v1/galleries',
            '/api/v1/photos',
          ]) {
            app.onlyWhile(() => capabilities().eventsEnabled, path);
          }
          registerEventEndpoints(
            app,
            events,
            staff.auth,
            reads: reads(),
            // Each guest who opens a gallery asks for all of its photos.
            photoReads: RateLimiter(maxRequests: 6000, trustProxy: trustProxy),
          );
        }
        if (trivia != null) {
          app.onlyWhile(() => capabilities().triviaEnabled, '/api/v1/trivia');
          registerTriviaEndpoints(
            app,
            trivia,
            staff.auth,
            trustProxy: trustProxy,
          );
        }
        if (fiscal != null) {
          registerFiscalEndpoints(app, fiscal, staff.auth);
        }
        if (integrations != null) {
          registerIntegrationEndpoints(app, integrations, staff.auth);
        }
        if (statistics != null) {
          registerStatisticsEndpoints(
            app,
            statistics,
            tillStatistics,
            staff.auth,
          );
        }
        if (activity != null) {
          registerActivityEndpoints(app, activity, staff.auth);
        }
        if (assistant != null) {
          registerAssistantEndpoints(app, assistant, staff.auth);
        }
        if (weather != null) {
          registerWeatherEndpoints(app, weather, staff.auth);
        }
        if (stock != null) {
          registerStockEndpoints(app, stock, staff.auth);
        }
        if (venueCode != null) {
          app.onlyWhile(
            () => capabilities().venueCodeEnabled,
            getVenueCode.path,
          );
          registerVenueCodeEndpoints(app, venueCode, staff.auth);
        }
        if (songs != null) {
          app.onlyWhile(
            () => capabilities().songRequestsEnabled,
            requestSong.path,
          );
          registerSongEndpoints(
            app,
            songs,
            staff.auth,
            venueCodeGate: venueCodeGate,
            reads: reads(),
            trustProxy: trustProxy,
          );
        }
        if (reservations != null) {
          registerReservationEndpoints(
            app,
            reservations,
            staff.auth,
            takesNew: canReserve,
            reads: reads(),
            trustProxy: trustProxy,
          );
        }
        if (takeaway != null) {
          app.onlyWhile(() => collecting() != null, getTakeaway.path);
          registerTakeawayEndpoints(app, takeaway, staff.auth, reads: reads());
        }
        if (features != null) {
          registerFeatureEndpoints(app, features, staff.auth);
        }
        if (health != null) {
          registerServerHealthEndpoints(app, health, staff.auth);
        }
        if (live != null) {
          app.serveLive(
            liveUpdatesPath,
            live,
            SessionAuthenticator.inBackground(staff.auth),
          );
        }
        if (push != null) {
          registerPushEndpoints(app, push, staff.auth);
        }
        if (orderNotices != null) {
          registerOrderNoticeEndpoints(
            app,
            orderNotices,
            reads: reads(),
            trustProxy: trustProxy,
          );
        }
        if (bills != null) {
          registerBillEndpoints(app, bills, staff.auth);
        }
        if (cashReports != null) {
          registerCashReportEndpoints(app, cashReports, staff.auth);
        }
        if (tickets != null) {
          registerTicketEndpoints(app, tickets, staff.auth);
        }
        if (orders != null) {
          registerOrderEndpoints(
            app,
            orders,
            staff.auth,
            canPlace: canOrder,
            takeaway: collecting,
            venueCodeGate: venueCodeGate,
            hasOptions: hasOptions,
            happyHours: happyHoursNow,
            localTime: venueTime,
            reads: reads(),
            trustProxy: trustProxy,
          );
        }
        if (calls != null) {
          registerTableCallEndpoints(
            app,
            calls,
            staff.auth,
            canCall: canOrder,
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

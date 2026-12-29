import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:relic/relic.dart' hide Result, SameSite;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';

bool _always() => true;

const _password = 'kava ob petih';

/// A running server with the example menu, and people who use it: a guest, an
/// admin, and a waiter called Ana.
typedef OpenVenue = ({
  OnlinePaymentService onlinePayments,
  int port,
  TavernDatabase database,
  String databaseUrl,
  Browser guest,
  Browser boss,
  Browser waiter,
});

/// Starts a server on a new database. It stops after the test.
Future<OpenVenue> openVenue(
  TestPostgres postgres, {
  bool onlineOrdering = true,
  bool itemOptions = true,
  bool hasEvents = true,
  bool hasTrivia = true,
  bool takeaway = true,
  bool venueCode = false,
  bool Function() isHappyHourOn = _always,
  bool Function() hasTimeZone = _always,
  DateTime Function() clock = DateTime.now,
  bool songRequests = true,
  bool reservations = true,
  Map<String, String> environment = const {},
  Uri? publicUrl,
  HttpClient? http,
  Duration notificationRetryAfter = PushService.defaultRetryAfter,
  Uri? besteron,
  Uri? messages,
  WeatherService? weather,
  WeatherService? Function()? forecasting,
  VenueCapabilities Function()? capabilities,
  Future<FeatureService> Function(TavernDatabase database)? features,
}) async {
  final databaseUrl = postgres.url(await postgres.createDatabase());
  final database = (await TavernDatabase.open(
    {...environment, 'DATABASE_URL': databaseUrl},
    defaultMigrations: Directory('migrations'),
    defaultAuthMigrations: Directory('../../packages/realm_auth/migrations'),
    publicUrl: publicUrl,
    http: http,
    notificationRetryAfter: notificationRetryAfter,
  ))!;
  await database.menu.replace(readMenuFile(File('example/menu.json')));
  final pool = openDatabase(databaseUrl);
  addTearDown(pool.close);
  final wall = await VenueClock.open(
    pool,
    timeZone: 'Europe/London',
    clock: clock,
  );
  final onlinePayments = database.onlinePayments(besteronStandIn: besteron);
  final reservationService = await database.reservations(
    'Europe/London',
    clock: clock,
    messagesStandIn: messages,
  );
  final app = createTavernServerApp(
    venue: database.venue,
    branding: database.branding,
    openingHours: database.openingHours,
    menu: database.menu,
    staff: database.staff,
    menuEditing: database.menuEditing,
    happyHours: await database.happyHours(
      'Europe/London',
      isOn: isHappyHourOn,
      clock: clock,
    ),
    tables: database.tables,
    orders: database.orders,
    tickets: database.tickets,
    bills: database.bills,
    cashReports: database.cashReports,
    shifts: database.shifts,
    recipes: database.recipes,
    checklists: database.checklists,
    events: database.eventPublishing,
    trivia: database.trivia,
    statistics: database.statistics,
    activity: database.activity,
    tillStatistics: database.tillStatistics,
    stock: database.stock,
    integrations: database.integrations,
    fiscal: database.fiscal,
    calls: database.calls,
    onlinePayments: onlinePayments,
    assistant: database.assistant,
    weather: forecasting ?? () => weather,
    live: database.live,
    push: database.push,
    orderNotices: database.orderNotices,
    venueCode: database.venueCode,
    takeaway: await database.takeaway('Europe/London', clock: clock),
    songs: database.songs,
    reservations: reservationService,
    health: database.health,
    features: await features?.call(database),
    localTime: () async => hasTimeZone() ? (await wall.now()).local : null,
    capabilities:
        capabilities ??
        () => VenueCapabilities(
          onlineOrderingEnabled: onlineOrdering,
          itemOptionsEnabled: itemOptions,
          eventsEnabled: hasEvents,
          triviaEnabled: hasTrivia,
          takeawayEnabled: takeaway,
          venueCodeEnabled: venueCode,
          songRequestsEnabled: songRequests,
          reservationsEnabled: reservations,
        ),
  );
  final server = await app.serve(
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
  addTearDown(() async {
    await app.close();
    await reservationService.close();
    await database.close();
  });
  Browser open() {
    final browser = Browser(server.port);
    addTearDown(browser.close);
    return browser;
  }

  final boss = open();
  await boss.call(
    completeSetup,
    CompleteSetupRequest(
      token: (await database.auth.newSetupToken())!,
      email: 'boss@example.com',
      password: _password,
    ),
  );
  await boss.call(
    confirmPassword,
    const ConfirmPasswordRequest(password: _password),
  );
  final invite = await boss.call(
    addStaff,
    const AddStaffRequest(
      displayName: 'Ana',
      email: 'ana@example.com',
      role: .member,
    ),
  );
  final waiter = open();
  await waiter.call(
    acceptInvite,
    AcceptInviteRequest(token: invite.valueOrNull!.token, password: _password),
  );
  return (
    onlinePayments: onlinePayments,
    port: server.port,
    database: database,
    databaseUrl: databaseUrl,
    guest: open(),
    boss: boss,
    waiter: waiter,
  );
}

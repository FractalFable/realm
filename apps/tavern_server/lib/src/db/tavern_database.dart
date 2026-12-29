import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:tavern_core/tavern_core.dart'
    show MessageChannel, TavernFeature, WeatherPlace, WeatherSource;
import 'package:tavern_protocol/tavern_protocol.dart'
    show
        FeaturesDto,
        billsChangedEvent,
        checklistsChangedEvent,
        featuresChangedEvent,
        fiscalChangedEvent,
        ordersChangedEvent,
        reservationsChangedEvent,
        songsChangedEvent,
        stockChangedEvent,
        tableCallsChangedEvent,
        tablesChangedEvent,
        takeawayChangedEvent,
        triviaChangedEvent,
        venueCodeChangedEvent;

import '../activity/repositories/activity_repository.dart';
import '../assistant/lookups/assistant_lookups.dart';
import '../assistant/services/assistant_service.dart';
import '../bills/repositories/bill_discount_repository.dart';
import '../bills/repositories/bill_move_repository.dart';
import '../bills/repositories/bill_repository.dart';
import '../bills/repositories/payment_undo_repository.dart';
import '../bills/repositories/refund_repository.dart';
import '../bills/services/bill_service.dart';
import '../calls/repositories/table_call_repository.dart';
import '../calls/services/table_call_service.dart';
import '../cash_reports/repositories/cash_report_repository.dart';
import '../cash_reports/services/cash_report_service.dart';
import '../checklists/repositories/checklist_repository.dart';
import '../checklists/services/checklist_service.dart';
import '../events/repositories/event_repository.dart';
import '../events/services/event_service.dart';
import '../features/repositories/feature_repository.dart';
import '../features/services/feature_service.dart';
import '../fiscal/eblagajna/eblagajna_till.dart';
import '../fiscal/repositories/fiscal_queue_repository.dart';
import '../fiscal/repositories/fiscal_repository.dart';
import '../fiscal/sales/till_sales_repository.dart';
import '../fiscal/sales/till_sales_worker.dart';
import '../fiscal/services/fiscal_service.dart';
import '../fiscal/services/fiscal_worker.dart';
import '../happy_hours/repositories/happy_hour_repository.dart';
import '../happy_hours/services/happy_hour_service.dart';
import '../health/repositories/server_health_repository.dart';
import '../health/service_watch.dart';
import '../health/services/server_health_service.dart';
import '../integrations/integration_settings.dart';
import '../integrations/repositories/integration_repository.dart';
import '../integrations/services/integration_service.dart';
import '../menu/repositories/menu_edit_repository.dart';
import '../menu/repositories/postgres_menu_repository.dart';
import '../menu/services/menu_edit_service.dart';
import '../messages/message_key.dart';
import '../messages/message_service.dart';
import '../orders/repositories/order_removal_repository.dart';
import '../orders/repositories/order_repository.dart';
import '../orders/services/order_service.dart';
import '../payments/besteron.dart';
import '../payments/payment_provider.dart';
import '../payments/repositories/online_payment_repository.dart';
import '../payments/services/online_payment_service.dart';
import '../push/repositories/order_notice_repository.dart';
import '../push/repositories/push_repository.dart';
import '../push/services/order_notice_service.dart';
import '../push/services/push_service.dart';
import '../recipes/repositories/recipe_repository.dart';
import '../recipes/services/recipe_service.dart';
import '../reservations/repositories/reservation_repository.dart';
import '../reservations/services/reservation_messenger.dart';
import '../reservations/services/reservation_service.dart';
import '../shifts/repositories/shift_repository.dart';
import '../shifts/services/shift_service.dart';
import '../songs/repositories/song_repository.dart';
import '../songs/services/song_service.dart';
import '../staff/repositories/staff_repository.dart';
import '../staff/services/staff_service.dart';
import '../statistics/repositories/statistics_repository.dart';
import '../statistics/repositories/till_statistics_repository.dart';
import '../statistics/services/till_statistics_service.dart';
import '../stock/repositories/stock_repository.dart';
import '../stock/services/stock_service.dart';
import '../tables/repositories/table_repository.dart';
import '../tables/services/table_service.dart';
import '../takeaway/repositories/takeaway_repository.dart';
import '../takeaway/services/takeaway_service.dart';
import '../tickets/repositories/ticket_repository.dart';
import '../tickets/services/ticket_service.dart';
import '../trivia/repositories/trivia_game_repository.dart';
import '../trivia/repositories/trivia_question_repository.dart';
import '../trivia/services/trivia_service.dart';
import '../venue/repositories/postgres_venue_repository.dart';
import '../venue/services/branding_service.dart';
import '../venue/services/opening_hours_service.dart';
import '../venue_code/repositories/venue_code_repository.dart';
import '../venue_code/services/venue_code_service.dart';
import '../weather/services/weather_service.dart';
import '../weather/weather_provider.dart';
import 'venue_clock.dart';

/// Tavern's Postgres database, with every migration applied.
final class TavernDatabase._(
  final Pool<void> _pool,
  final IntegrationSettings _integrationSettings,
  final Uri? _publicUrl,
  final HttpClient? _http,
  final Duration _notificationRetryAfter,
  final PasswordHasher _hasher,
) {
  /// Opens the database that `DATABASE_URL_FILE` or `DATABASE_URL` in
  /// [environment] names, and applies pending migrations. Returns `null` if
  /// neither is set. Also reads the [IntegrationSettings] in [environment].
  ///
  /// Tavern's migrations come from the folder `MIGRATIONS_DIR`, or
  /// [defaultMigrations]. Those of `realm_auth`, which run first, come from
  /// `AUTH_MIGRATIONS_DIR`, or [defaultAuthMigrations].
  ///
  /// [publicUrl] is where people reach this server. Notifications and online
  /// payments need it. Notifications go out through [http], and once more
  /// after [notificationRetryAfter] if the first try did not work.
  ///
  /// Only tests replace [hasher], because a real hash is slow on purpose.
  static Future<TavernDatabase?> open(
    Map<String, String> environment, {
    required Directory defaultMigrations,
    required Directory defaultAuthMigrations,
    Uri? publicUrl,
    HttpClient? http,
    Duration notificationRetryAfter = PushService.defaultRetryAfter,
    PasswordHasher hasher = const PasswordHasher(),
  }) async {
    final url = readSecret(environment, 'DATABASE_URL');
    if (url == null) {
      return null;
    }
    final integrationSettings = IntegrationSettings.fromEnvironment(
      environment,
    );
    final settings = ServerSettings(environment);
    final migrations = [
      authMigrations(
        settings.readFolder(
          'AUTH_MIGRATIONS_DIR',
          ifUnset: defaultAuthMigrations,
        ),
      ),
      MigrationSource.fromDirectory(
        'tavern',
        settings.readFolder('MIGRATIONS_DIR', ifUnset: defaultMigrations),
      ),
    ];
    final pool = await openMigratedDatabase(url, migrations);
    return TavernDatabase._(
      pool,
      integrationSettings,
      publicUrl,
      http,
      notificationRetryAfter,
      hasher,
    );
  }

  /// The venue's menu.
  late final PostgresMenuRepository menu = PostgresMenuRepository(_pool);

  /// Changes the menu.
  late final MenuEditService menuEditing = MenuEditService(
    MenuEditRepository(_pool),
  );

  /// The venue's name, branding and opening hours.
  late final PostgresVenueRepository venue = PostgresVenueRepository(_pool);

  /// Changes the venue's name, color and logo.
  late final BrandingService branding = BrandingService(venue);

  /// Changes when the venue is open.
  late final OpeningHoursService openingHours = OpeningHoursService(venue);

  /// Signs staff in and out.
  late final AuthService auth = AuthService(
    AuthRepository(_pool),
    OneTimeTokenRepository(_pool),
    hasher: _hasher,
  );

  /// The people who work at the venue.
  late final StaffService staff = StaffService(
    auth,
    AccountService(_pool, onChanged: StaffRepository.noteAccountChange),
    StaffRepository(_pool),
  );

  /// The venue's tables.
  late final TableService tables = TableService(
    TableRepository(_pool),
    onChanged: () => live.publish(tablesChangedEvent),
  );

  /// What guests have to type to order at a table, if the venue wants that.
  late final VenueCodeService venueCode = VenueCodeService(
    VenueCodeRepository(_pool),
    onChanged: () => live.publish(venueCodeChangedEvent),
  );

  /// Which songs guests want to hear.
  late final SongService songs = SongService(
    SongRepository(_pool),
    onChanged: () => live.publish(songsChangedEvent),
  );

  /// What guests order.
  late final OrderService orders = OrderService(
    OrderRepository(_pool),
    OrderRemovalRepository(_pool),
    onChanged: _ordersChanged,
    onPlaced: (order, takenBy) => unawaited(
      push.notify(
        order.table.isTakeaway ? .takeaway : .order,
        table: order.table,
        except: takenBy,
      ),
    ),
  );

  /// Lets guests order without a table while the venue is open, by the clock of
  /// its [timeZone], such as `Europe/London`. Throws a [StateError] if there is
  /// no such time zone. Tests can set the [clock].
  Future<TakeawayService> takeaway(
    String timeZone, {
    DateTime Function() clock = DateTime.now,
  }) async => takeawayBy(
    await VenueClock.open(_pool, timeZone: timeZone, clock: clock),
  );

  /// Like [takeaway], by a [clock] that can follow the venue to another time
  /// zone.
  TakeawayService takeawayBy(VenueClock clock) => TakeawayService(
    TakeawayRepository(_pool),
    venue,
    clock,
    onChanged: () => live.publish(takeawayChangedEvent),
  );

  /// What the venue has turned on: what admins say, or else the [defaults] from
  /// the server's own settings. Call it once.
  ///
  /// [openWeather] connects to a weather service. Throws a [StateError] if the
  /// server's own settings have [problems] and still count, such as takeaway in a
  /// time zone that does not exist.
  Future<FeatureService> features(
    FeaturesDto defaults, {
    required WeatherProvider Function(WeatherPlace place, WeatherSource source)
    openWeather,
    Map<TavernFeature, String> problems = const {},
  }) => FeatureService.open(
    FeatureRepository(_pool),
    defaults: defaults,
    isTimeZone: (name) => VenueClock.isTimeZone(_pool, name),
    problems: problems,
    openForecast: (place, source) =>
        WeatherService(health.watchWeather(openWeather(place, source))),
    onWeather: ({required isOn}) => health.hasWeather = isOn,
    onChanged: () => live.publish(featuresChangedEvent),
  );

  /// The clock on the venue's wall, wherever [features] say that it is.
  VenueClock clockOf(FeatureService features) =>
      // Whatever is new and needs the right time is off as long as nobody has
      // said.
      VenueClock(_pool, timeZone: () => features.now.timeZone ?? 'UTC');

  /// What the venue's clock shows, as if that were UTC, or `null` as long as
  /// nobody has said in [features] where it is.
  Future<DateTime?> localTimeOf(FeatureService features) async =>
      features.now.timeZone == null
      ? null
      : (await clockOf(features).now()).local;

  /// When things on the menu cost less by the clock of [timeZone], as for
  /// [takeaway], while it [isOn].
  Future<HappyHourService> happyHours(
    String timeZone, {
    required bool Function() isOn,
    DateTime Function() clock = DateTime.now,
  }) async => HappyHourService(
    HappyHourRepository(_pool),
    await VenueClock.open(_pool, timeZone: timeZone, clock: clock),
    isOn: isOn,
  );

  /// Like [happyHours], if [features] say so and by their clock.
  HappyHourService happyHoursOf(FeatureService features) => HappyHourService(
    HappyHourRepository(_pool),
    clockOf(features),
    isOn: () => features.now.isOn(.happyHour),
  );

  /// Tells staff about checklists that are late, if [features] say so.
  Future<void> tellLateChecklists(FeatureService features) async {
    if (features.now.isOn(.lateChecklists)) {
      await checklists.tellLate(await clockOf(features).now());
    }
  }

  /// Lets guests ask for a table while the venue is open, by the clock of its
  /// [timeZone], as for [takeaway].
  Future<ReservationService> reservations(
    String timeZone, {
    DateTime Function() clock = DateTime.now,
    Uri? messagesStandIn,
  }) async => reservationsBy(
    await VenueClock.open(_pool, timeZone: timeZone, clock: clock),
    messagesStandIn: messagesStandIn,
  );

  /// Like [reservations], by a [clock] that can follow the venue to another time
  /// zone. Tests can set a [messagesStandIn]. Close it before the database.
  ReservationService reservationsBy(VenueClock clock, {Uri? messagesStandIn}) {
    final reservations = ReservationRepository(_pool);
    void onChanged() => live.publish(reservationsChangedEvent);
    return ReservationService(
      reservations,
      venue,
      clock,
      messenger: ReservationMessenger(
        reservations,
        messages(standIn: messagesStandIn),
        venue,
        clock,
        publicUrl: _publicUrl,
        onChanged: onChanged,
        onError: (error) => stderr.writeln('Message to a guest: $error'),
      ),
      onChanged: onChanged,
      onRequested: () => unawaited(push.notify(.reservation)),
    );
  }

  /// Writes to guests by email and text message. Tests can set a [standIn] for
  /// the services that deliver them.
  MessageService messages({Uri? standIn}) => MessageService(
    loadKey: (channel) => integrations.keyFor(switch (channel) {
      .email => .email,
      .sms => .sms,
    }),
    open: (channel, key) => switch (openMessageSender(
      channel,
      key,
      client: _client,
      standIn: standIn,
    )) {
      null => null,
      final sender => WatchedMessages(
        sender,
        health.watch(switch (channel) {
          .email => .email,
          .sms => .sms,
        }, key: key),
      ),
    },
  );

  /// What the bar and the kitchen have to make.
  late final TicketService tickets = TicketService(
    TicketRepository(_pool),
    onChanged: _ordersChanged,
  );

  /// What the tables still have to pay.
  late final BillService bills = BillService(
    BillRepository(_pool),
    BillMoveRepository(_pool),
    PaymentUndoRepository(_pool),
    RefundRepository(_pool),
    BillDiscountRepository(_pool),
    onPaid: () => live.publish(billsChangedEvent),
    onReversed: () {
      live
        ..publish(billsChangedEvent)
        ..publish(fiscalChangedEvent);
    },
    onMoved: _ordersChanged,
  );

  /// What staff count at the end of a shift.
  late final CashReportService cashReports = CashReportService(
    CashReportRepository(_pool),
  );

  /// Who works when.
  late final ShiftService shifts = ShiftService(ShiftRepository(_pool));

  /// How staff make things.
  late final RecipeService recipes = RecipeService(RecipeRepository(_pool));

  /// What staff have to do again and again.
  late final ChecklistService checklists = ChecklistService(
    ChecklistRepository(_pool),
    onChanged: () => live.publish(checklistsChangedEvent),
    onLate: (names) => unawaited(push.notify(.checklist, checklists: names)),
  );

  /// The venue's events and photo galleries.
  late final EventRepository events = EventRepository(_pool);

  /// Publishes events and photos.
  late final EventService eventPublishing = EventService(events);

  /// What the venue can ask in a quiz.
  late final TriviaQuestionRepository triviaQuestions =
      TriviaQuestionRepository(_pool);

  /// The quiz that is on.
  late final TriviaGameRepository triviaGames = TriviaGameRepository(_pool);

  /// Runs the quiz.
  late final TriviaService trivia = TriviaService(
    triviaQuestions,
    triviaGames,
    onChanged: () => live.publish(triviaChangedEvent),
  );

  /// The venue's API keys for outside services.
  late final IntegrationService integrations = IntegrationService(
    _integrationSettings,
    _integrationKeys,
    // So that the admin does not have to wait for the sales of a new till.
    onSaved: (provider) {
      if (provider == .posFiscal) {
        tillSalesWorker.runSoon();
      }
    },
  );
  late final _integrationKeys = IntegrationRepository(_pool);

  /// Notifies the staff's phones and tablets.
  late final PushService push = PushService(
    PushRepository(_pool),
    vault: _integrationSettings.vault,
    venueId: _integrationKeys.venueId,
    publicUrl: _publicUrl,
    http: _http,
    retryAfter: _notificationRetryAfter,
    onOutcome: (outcome, host, sentAt) =>
        health.watch(.notifications).note(switch (outcome) {
          // Browsers go, which is not the push service's fault.
          .sent || .gone => null,
          .unavailable => (problem: .unavailable, detail: host),
          .refused => (problem: .failed, detail: host),
        }, askedAt: sentAt),
  );

  /// Tells guests when their takeaway orders are ready.
  late final OrderNoticeService orderNotices = OrderNoticeService(
    OrderNoticeRepository(_pool),
    push,
  );

  void _ordersChanged() {
    live.publish(ordersChangedEvent);
    unawaited(orderNotices.sendNews());
  }

  /// Whether the server and what it depends on are working. The server has
  /// started when somebody first asks for this.
  late final ServerHealthService health = ServerHealthService(
    ServerHealthRepository(_pool),
    integrations,
    keyed: {
      .payments: (
        provider: .payments,
        isKey: (key) => Besteron.tryParse(key, client: _client) != null,
      ),
      .till: (
        provider: .posFiscal,
        isKey: (key) => EblagajnaTill.accountIn(key) != null,
      ),
      .assistant: (
        provider: .aiLlm,
        isKey: (key) => openLlm(key, client: _client) != null,
      ),
      .email: (provider: .email, isKey: (key) => _isMessageKey(.email, key)),
      .sms: (provider: .sms, isKey: (key) => _isMessageKey(.sms, key)),
    },
    canNotify: () async => (await push.key()).publicKey != null,
  );

  bool _isMessageKey(MessageChannel channel, String key) =>
      openMessageSender(channel, key, client: _client) != null;

  late final EblagajnaTill _till = EblagajnaTill(
    () => integrations.keyFor(.posFiscal),
    watch: (key) => health.watch(.till, key: key),
  );

  late final _tillSales = TillSalesRepository(_pool);

  /// The fiscal receipts that the venue's till makes.
  late final FiscalService fiscal = FiscalService(
    FiscalRepository(_pool),
    till: _till.current,
    lastSalesDay: () async => switch (await _till.reports()) {
      null => null,
      final till => await _tillSales.latestDay(till.tillId),
    },
    onChanged: () => live.publish(fiscalChangedEvent),
  );

  /// Sends closed bills to the till once it is started. Stop it before [close].
  late final FiscalWorker fiscalWorker = FiscalWorker(
    FiscalQueueRepository(_pool),
    till: _till.current,
    onChanged: () => live.publish(fiscalChangedEvent),
    onError: (error) => stderr.writeln('Fiscal receipts: $error'),
  );

  /// Reads what the till sold once it is started. Stop it before [close].
  late final TillSalesWorker tillSalesWorker = TillSalesWorker(
    _tillSales,
    till: _till.reports,
    onError: (error) => stderr.writeln("The till's sales: $error"),
  );

  /// Guests who want the staff to come to their table.
  late final TableCallService calls = TableCallService(
    TableCallRepository(_pool),
    onChanged: () => live.publish(tableCallsChangedEvent),
    onCall: (kind, table) => unawaited(
      push.notify(switch (kind) {
        .waiter => .waiter,
        .bill => .bill,
      }, table: table),
    ),
  );

  /// What staff did that admins may want to look at.
  late final ActivityRepository activity = ActivityRepository(_pool);

  /// How much the venue sells.
  late final StatisticsRepository statistics = StatisticsRepository(_pool);

  /// What the venue's till sold, with or without Tavern.
  late final TillStatisticsService tillStatistics = TillStatisticsService(
    TillStatisticsRepository(_pool),
    tillId: () async => (await _till.reports())?.tillId,
    health: () => health.checkService(.till),
  );

  /// What the venue counts, such as kegs and bottles.
  late final StockService stock = StockService(
    StockRepository(_pool),
    onChanged: () => live.publish(stockChangedEvent),
  );

  /// Answers questions of staff.
  late final AssistantService assistant = AssistantService(
    loadKey: () => integrations.keyFor(.aiLlm),
    open: (key) => switch (openLlm(key, client: _client)) {
      null => null,
      final llm => WatchedLlm(llm, health.watch(.assistant, key: key)),
    },
    lookups: AssistantLookups(
      menu: menu.load,
      stock: stock.load,
      recipes: recipes.load,
      bills: bills.open,
      calls: calls.open,
      sales: statistics.sales,
    ),
    menu: menu.load,
    stock: stock.load,
    onError: (error) => stderr.writeln('Assistant: ${error.reason}'),
  );

  /// Lets guests pay online. Tests can set a [besteronStandIn].
  OnlinePaymentService onlinePayments({Uri? besteronStandIn}) =>
      OnlinePaymentService(
        OnlinePaymentRepository(_pool),
        loadKey: () => integrations.keyFor(.payments),
        open: (key) => paymentProvider(key, standIn: besteronStandIn),
        venueName: () async => (await venue.load()).branding.name,
        publicUrl: _publicUrl,
        onChanged: () => live.publish(billsChangedEvent),
      );

  /// The payment service that [key] is for, or `null` if there is none.
  PaymentProvider? paymentProvider(String key, {Uri? standIn}) =>
      switch (Besteron.tryParse(key, client: _client, standIn: standIn)) {
        null => null,
        final besteron => WatchedPayments(
          besteron,
          health.watch(.payments, key: key),
        ),
      };

  /// Calls outside services.
  final http.Client _client = http.Client();

  /// Tells the staff's screens about changes.
  final LiveHub live = LiveHub();

  /// Closes all connections.
  Future<void> close() async {
    await push.close();
    _till.close();
    _client.close();
    await _pool.close();
  }
}

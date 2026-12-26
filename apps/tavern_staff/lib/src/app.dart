import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_branding/tavern_branding.dart';
import 'package:tavern_cash_reports/tavern_cash_reports.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';
import 'package:tavern_features_admin/tavern_features_admin.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';
import 'package:tavern_health/tavern_health.dart';
import 'package:tavern_hours_admin/tavern_hours_admin.dart';
import 'package:tavern_integrations/tavern_integrations.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';
import 'package:tavern_notifications/tavern_notifications.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_order_entry/tavern_order_entry.dart';
import 'package:tavern_recipes/tavern_recipes.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';
import 'package:tavern_shifts/tavern_shifts.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';
import 'package:tavern_staff_admin/tavern_staff_admin.dart';
import 'package:tavern_statistics/tavern_statistics.dart';
import 'package:tavern_stock/tavern_stock.dart';
import 'package:tavern_tables/tavern_tables.dart';
import 'package:tavern_tickets/tavern_tickets.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';
import 'package:tavern_venue/tavern_venue.dart';
import 'package:tavern_venue_code/tavern_venue_code.dart';
import 'package:tavern_weather/tavern_weather.dart';

import 'assistant.dart';
import 'muted_sounds.dart';
import 'staff_shell.dart';
import 'staff_texts.dart';
import 'station_display.dart';

/// Root of the Flutter web app for Tavern staff and venue managers.
class TavernStaffApp extends StatefulWidget {
  /// Creates a [TavernStaffApp] configured from runtime [bootstrap].
  const TavernStaffApp({
    required this.bootstrap,
    required this.authRepository,
    required this.staffRepository,
    required this.menuRepository,
    required this.tableRepository,
    required this.orderRepository,
    required this.orderEntryRepository,
    required this.ticketRepository,
    required this.shiftRepository,
    required this.weatherRepository,
    required this.recipeRepository,
    required this.checklistRepository,
    required this.statisticsRepository,
    required this.stockRepository,
    required this.venueCodeRepository,
    required this.songRequestRepository,
    required this.reservationRepository,
    required this.assistantRepository,
    required this.integrationRepository,
    required this.healthRepository,
    required this.brandingRepository,
    required this.featureRepository,
    required this.hoursRepository,
    required this.logoPicker,
    required this.onBrandingChanged,
    required this.billRepository,
    required this.cashReportRepository,
    required this.notificationRepository,
    required this.pushDevice,
    required this.fiscalRepository,
    required this.eventRepository,
    required this.photoPicker,
    required this.triviaHostRepository,
    required this.triviaQuestionRepository,
    super.key,
    this.themeMode = .system,
  });

  /// Runtime venue branding and capability flags.
  final VenueBootstrap bootstrap;

  /// Signs staff in and out.
  final AuthRepository authRepository;

  /// Manages staff accounts.
  final StaffRepository staffRepository;

  /// Reads and changes the menu.
  final MenuAdminRepository menuRepository;

  /// Reads and changes the tables.
  final TableRepository tableRepository;

  /// Shows orders and moves them on.
  final OrderBoardRepository orderRepository;

  /// Takes orders for guests at a table.
  final OrderEntryRepository orderEntryRepository;

  /// Shows the bar and the kitchen what to make.
  final TicketRepository ticketRepository;

  /// Reads and changes the shift schedule.
  final ShiftRepository shiftRepository;

  /// Reads the weather forecast, if the venue wants one.
  final WeatherRepository weatherRepository;

  /// Reads and changes the recipes.
  final RecipeRepository recipeRepository;

  /// Reads and changes what staff have to do every day.
  final ChecklistRepository checklistRepository;

  /// Reads how much the venue sells.
  final StatisticsRepository statisticsRepository;

  /// Reads and changes what is in stock.
  final StockRepository stockRepository;

  /// Reads and changes the code that guests need to order at a table.
  final VenueCodeRepository venueCodeRepository;

  /// Reads the songs that guests want to hear, and decides about them.
  final SongRequestRepository songRequestRepository;

  /// Reads what guests have reserved, and answers them.
  final StaffReservationRepository reservationRepository;

  /// Asks the assistant, if the venue has one.
  final AssistantRepository assistantRepository;

  /// Manages the venue's API keys.
  final IntegrationRepository integrationRepository;

  /// Asks the server how it is doing.
  final HealthRepository healthRepository;

  /// Changes the venue's branding.
  final BrandingRepository brandingRepository;

  /// Turns parts of the app on and off, and says when somebody has.
  final FeatureRepository featureRepository;

  /// Reads and changes the opening hours.
  final HoursAdminRepository hoursRepository;

  /// Finds a logo on this device.
  final LogoPicker logoPicker;

  /// Called after an admin has changed the branding or the features, so that
  /// [bootstrap] can follow.
  final VoidCallback onBrandingChanged;

  /// Shows bills, takes payments for them, and moves them.
  final BillRepository billRepository;

  /// Takes what staff count at the end of a shift.
  final CashReportRepository cashReportRepository;

  /// Tells the server which device to notify.
  final NotificationRepository notificationRepository;

  /// Shows notifications while the app is closed.
  final PushDevice pushDevice;

  /// Follows fiscal receipts, and sets the till up.
  final FiscalRepository fiscalRepository;

  /// Publishes events and photo galleries.
  final EventAdminRepository eventRepository;

  /// Finds photos on this device.
  final PhotoPicker photoPicker;

  /// Runs the quiz.
  final TriviaHostRepository triviaHostRepository;

  /// Reads and changes the questions of the quiz.
  final TriviaQuestionRepository triviaQuestionRepository;

  /// Theme brightness mode used by [MaterialApp].
  final ThemeMode themeMode;

  @override
  State<TavernStaffApp> createState() => _TavernStaffAppState();
}

class _TavernStaffAppState extends State<TavernStaffApp> {
  late final GoRouter _router = GoRouter(
    // A mistyped address opens the app.
    onException: (_, _, router) => router.go('/'),
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => _withVenue(
          (bootstrap) => AuthGate(
            heading: VenueTitle(branding: bootstrap.branding),
            child: StaffShell(
              bootstrap: bootstrap,
              onBrandingChanged: () => widget.onBrandingChanged(),
            ),
          ),
        ),
      ),
      // Addresses of their own, so that a tablet can always open its display.
      for (final station in PrepStation.values)
        GoRoute(
          path: stationPath(station),
          builder: (_, _) => _withVenue(
            (bootstrap) => AuthGate(
              heading: VenueTitle(branding: bootstrap.branding),
              child: StationDisplay(
                venueName: bootstrap.branding.name,
                station: station,
              ),
            ),
          ),
        ),
      // The server prints the first link, and an admin passes on the second.
      GoRoute(
        path: '/setup/:token',
        builder: (context, state) => SetupScreen(
          key: ValueKey(state.uri), // A new link starts with a clean form.
          token: state.pathParameters['token']!,
          onDone: () => _enterByLink(context),
        ),
      ),
      GoRoute(
        path: '/invite/:token',
        builder: (context, state) => InviteScreen(
          key: ValueKey(state.uri), // A new link starts with a clean form.
          token: state.pathParameters['token']!,
          onDone: () => _enterByLink(context),
        ),
      ),
    ],
  );

  /// Builds a page that follows changes to the venue. The router builds pages
  /// only when the address changes.
  static Widget _withVenue(Widget Function(VenueBootstrap bootstrap) build) =>
      Builder(builder: (context) => build(context.watch<VenueBootstrap>()));

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  /// Also when the same person was signed in here before: the link has started
  /// a new session, and the server ended the old one.
  void _enterByLink(BuildContext context) {
    unawaited(context.read<NotificationsCubit>().start());
    _router.go('/');
  }

  static String? _person(SessionState state) =>
      state is SignedIn ? state.session.accountId : null;

  /// The server forgets the device with each session. So whoever signs in next
  /// has to tell it again, whatever screen they are on.
  static void _followSession(BuildContext context, SessionState state) {
    final notifications = context.read<NotificationsCubit>();
    if (state is SignedIn) {
      unawaited(notifications.start());
    } else {
      notifications.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final branding = widget.bootstrap.branding;
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: widget.bootstrap),
        RepositoryProvider.value(value: widget.authRepository),
        RepositoryProvider.value(value: widget.staffRepository),
        RepositoryProvider.value(value: widget.menuRepository),
        RepositoryProvider.value(value: widget.tableRepository),
        RepositoryProvider.value(value: widget.orderRepository),
        RepositoryProvider.value(value: widget.orderEntryRepository),
        RepositoryProvider.value(value: widget.ticketRepository),
        RepositoryProvider.value(value: widget.shiftRepository),
        RepositoryProvider.value(value: widget.weatherRepository),
        RepositoryProvider.value(value: widget.recipeRepository),
        RepositoryProvider.value(value: widget.checklistRepository),
        RepositoryProvider.value(value: widget.statisticsRepository),
        RepositoryProvider.value(value: widget.stockRepository),
        RepositoryProvider.value(value: widget.venueCodeRepository),
        RepositoryProvider.value(value: widget.songRequestRepository),
        RepositoryProvider.value(value: widget.reservationRepository),
        RepositoryProvider.value(value: widget.assistantRepository),
        RepositoryProvider.value(value: widget.integrationRepository),
        RepositoryProvider.value(value: widget.healthRepository),
        RepositoryProvider.value(value: widget.brandingRepository),
        RepositoryProvider.value(value: widget.featureRepository),
        RepositoryProvider.value(value: widget.hoursRepository),
        RepositoryProvider.value(value: widget.logoPicker),
        RepositoryProvider.value(value: widget.billRepository),
        RepositoryProvider.value(value: widget.cashReportRepository),
        RepositoryProvider.value(value: widget.fiscalRepository),
        RepositoryProvider.value(value: widget.eventRepository),
        RepositoryProvider.value(value: widget.photoPicker),
        RepositoryProvider.value(value: widget.triviaHostRepository),
        RepositoryProvider.value(value: widget.triviaQuestionRepository),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(
            create: (_) {
              final session = SessionCubit(widget.authRepository);
              unawaited(session.load());
              return session;
            },
          ),
          BlocProvider(create: (_) => MutedSounds()),
          BlocProvider(
            create: (context) {
              // Answers can come after the person has signed out.
              final sessions = context.read<SessionCubit>();
              return NotificationsCubit(
                widget.notificationRepository,
                widget.pushDevice,
                onRefused: () => unawaited(sessions.refresh()),
              );
            },
          ),
        ],
        child: BlocListener<SessionCubit, SessionState>(
          listenWhen: (before, now) => _person(before) != _person(now),
          listener: _followSession,
          child: AssistantKeeper(
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              onGenerateTitle: (context) =>
                  '${branding.name} — ${context.staffText('Staff')}',
              theme: buildRealmTheme(branding),
              darkTheme: buildRealmTheme(branding, brightness: .dark),
              themeMode: widget.themeMode,
              // Screen readers pick the voice by the language, which is that of
              // the texts: the browser's first one, or else English.
              supportedLocales: staffLocales,
              localeResolutionCallback: (wanted, supported) =>
                  supported.firstWhere(
                    (locale) => locale.languageCode == wanted?.languageCode,
                    orElse: () => supported.first,
                  ),
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder: (_, child) => FocusRing(child: child!),
              routerConfig: _router,
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_integrations/tavern_integrations.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_shifts/tavern_shifts.dart';
import 'package:tavern_staff_admin/tavern_staff_admin.dart';
import 'package:tavern_tables/tavern_tables.dart';
import 'package:tavern_tickets/tavern_tickets.dart';
import 'package:tavern_venue/tavern_venue.dart';

import 'muted_sounds.dart';
import 'staff_shell.dart';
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
    required this.ticketRepository,
    required this.shiftRepository,
    required this.integrationRepository,
    required this.billRepository,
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

  /// Shows the bar and the kitchen what to make.
  final TicketRepository ticketRepository;

  /// Reads and changes the shift schedule.
  final ShiftRepository shiftRepository;

  /// Manages the venue's API keys.
  final IntegrationRepository integrationRepository;

  /// Shows bills, takes payments for them, and moves them.
  final BillRepository billRepository;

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
        builder: (_, _) => AuthGate(
          heading: VenueTitle(branding: widget.bootstrap.branding),
          child: StaffShell(bootstrap: widget.bootstrap),
        ),
      ),
      // Addresses of their own, so that a tablet can always open its display.
      for (final station in PrepStation.values)
        GoRoute(
          path: stationPath(station),
          builder: (_, _) => AuthGate(
            heading: VenueTitle(branding: widget.bootstrap.branding),
            child: StationDisplay(
              venueName: widget.bootstrap.branding.name,
              station: station,
            ),
          ),
        ),
      // The server prints the first link, and an admin passes on the second.
      GoRoute(
        path: '/setup/:token',
        builder: (_, state) => SetupScreen(
          key: ValueKey(state.uri), // A new link starts with a clean form.
          token: state.pathParameters['token']!,
          onDone: () => _router.go('/'),
        ),
      ),
      GoRoute(
        path: '/invite/:token',
        builder: (_, state) => InviteScreen(
          key: ValueKey(state.uri), // A new link starts with a clean form.
          token: state.pathParameters['token']!,
          onDone: () => _router.go('/'),
        ),
      ),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final branding = widget.bootstrap.branding;
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: widget.authRepository),
        RepositoryProvider.value(value: widget.staffRepository),
        RepositoryProvider.value(value: widget.menuRepository),
        RepositoryProvider.value(value: widget.tableRepository),
        RepositoryProvider.value(value: widget.orderRepository),
        RepositoryProvider.value(value: widget.ticketRepository),
        RepositoryProvider.value(value: widget.shiftRepository),
        RepositoryProvider.value(value: widget.integrationRepository),
        RepositoryProvider.value(value: widget.billRepository),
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
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          title: '${branding.name} Staff',
          theme: buildRealmTheme(branding),
          darkTheme: buildRealmTheme(branding, brightness: .dark),
          themeMode: widget.themeMode,
          routerConfig: _router,
        ),
      ),
    );
  }
}

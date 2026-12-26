import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';
import 'package:tavern_venue/tavern_venue.dart';

import 'bill_closing.dart';
import 'cash_up.dart';
import 'checklists.dart';
import 'event_publishing.dart';
import 'feature_switching.dart';
import 'fiscal_receipts.dart';
import 'floor_section.dart';
import 'menu_editing.dart';
import 'order_board.dart';
import 'recipe_section.dart';
import 'reservations.dart';
import 'settings.dart';
import 'shift_schedule.dart';
import 'song_requests.dart';
import 'staff_accounts.dart';
import 'staff_texts.dart';
import 'statistics.dart';
import 'stock.dart';
import 'table_editing.dart';
import 'trivia_hosting.dart';

/// The frame around every section of the staff app.
class StaffShell extends StatefulWidget {
  /// Creates a shell for the venue in [bootstrap].
  const StaffShell({
    required this.bootstrap,
    required this.onBrandingChanged,
    super.key,
  });

  /// Branding and what the venue offers.
  final VenueBootstrap bootstrap;

  /// Called after an admin has changed the branding or the features, here or on
  /// another device.
  final VoidCallback onBrandingChanged;

  @override
  State<StaffShell> createState() => _StaffShellState();
}

class _StaffShellState extends State<StaffShell> {
  String _selected = _forEveryone.first.key;
  final _more = MenuController();

  /// Keeps what is on the screen when song requests or reservations are turned on
  /// or off, which changes what is around it.
  final _inside = GlobalKey();

  /// How many buttons fit at the bottom of a phone.
  static const _maxButtons = 5;

  static const _forEveryone = <_Section>[
    (key: 'orders', label: 'Orders', icon: Icons.receipt_long_outlined),
    (key: 'floor', label: 'Floor', icon: Icons.map_outlined),
    (key: 'bills', label: 'Bills', icon: Icons.point_of_sale_outlined),
    (key: 'menu', label: 'Menu', icon: Icons.restaurant_menu_outlined),
    (key: 'shifts', label: 'Shifts', icon: Icons.calendar_month_outlined),
    (key: 'checklists', label: 'Checklists', icon: Icons.checklist_outlined),
    (key: 'recipes', label: 'Recipes', icon: Icons.menu_book_outlined),
    (key: 'cash', label: 'Cash up', icon: Icons.payments_outlined),
    (key: 'stock', label: 'Stock', icon: Icons.inventory_2_outlined),
  ];

  /// Only if guests can ask for a table.
  static const _Section _reservations = (
    key: 'reservations',
    label: 'Reservations',
    icon: Icons.event_seat_outlined,
  );

  /// Only if the venue takes song requests.
  static const _Section _songs = (
    key: 'songs',
    label: 'Songs',
    icon: Icons.queue_music_outlined,
  );

  /// Only if the venue has a key for a language model.
  static const _Section _assistant = (
    key: 'assistant',
    label: 'Assistant',
    icon: Icons.auto_awesome_outlined,
  );

  /// Only if the venue has a use for a quiz.
  static const _Section _quiz = (
    key: 'quiz',
    label: 'Quiz',
    icon: Icons.quiz_outlined,
  );

  static const _Section _settings = (
    key: 'settings',
    label: 'Settings',
    icon: Icons.tune_outlined,
  );

  static const _forAdmins = <_Section>[
    (key: 'tables', label: 'Tables', icon: Icons.table_bar_outlined),
    (key: 'staff', label: 'Staff', icon: Icons.groups_outlined),
    (key: 'statistics', label: 'Statistics', icon: Icons.bar_chart_outlined),
  ];

  /// Only if the venue publishes events.
  static const _Section _events = (
    key: 'events',
    label: 'Events',
    icon: Icons.celebration_outlined,
  );

  /// Only if the till makes receipts, or has made some.
  static const _Section _receipts = (
    key: 'receipts',
    label: 'Receipts',
    icon: Icons.receipt_outlined,
  );

  void _select(_Section section) => setState(() => _selected = section.key);

  static Widget _icon(_Section section) => Semantics(
    identifier: 'tavern_staff_nav_${section.key}',
    child: switch (section.key) {
      'orders' => OrdersIcon(icon: section.icon),
      'songs' => SongsIcon(icon: section.icon),
      'checklists' => ChecklistsIcon(icon: section.icon),
      'reservations' => ReservationsIcon(icon: section.icon),
      _ => Icon(section.icon),
    },
  );

  /// The buttons at the bottom of a phone. What does not fit is behind "More".
  Widget _bottomBar(List<_Section> sections, int selected) {
    final direct = sections.length <= _maxButtons
        ? sections.length
        : _maxButtons - 1;
    // In one group with the menu, or a second tap on "More" would close the menu
    // and open it again.
    return TapRegion(
      groupId: _more,
      child: NavigationBar(
        key: const ValueKey('tavern_staff_nav_bar'),
        selectedIndex: min(selected, direct),
        onDestinationSelected: (index) {
          if (index < direct) {
            _more.close();
            _select(sections[index]);
          } else {
            _more.isOpen ? _more.close() : _more.open();
          }
        },
        destinations: [
          for (final section in sections.take(direct))
            NavigationDestination(
              icon: _icon(section),
              label: context.staffText(section.label),
            ),
          if (direct < sections.length)
            NavigationDestination(
              icon: MenuAnchor(
                controller: _more,
                menuChildren: [
                  for (final section in sections.skip(direct))
                    MenuItemButton(
                      key: ValueKey('tavern_staff_more_${section.key}'),
                      leadingIcon: _icon(section),
                      onPressed: () => _select(section),
                      child: Text(context.staffText(section.label)),
                    ),
                ],
                child: Semantics(
                  identifier: 'tavern_staff_nav_more',
                  child: MoreIcon(
                    hasSongs: sections.contains(_songs),
                    hasReservations: sections.contains(_reservations),
                  ),
                ),
              ),
              label: context.staffText('More'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FeatureFollower(
    onChanged: () => widget.onBrandingChanged(),
    child: OrderListener(
      child: BillKeeper(
        child: FiscalKeeper(
          child: SongKeeper(
            isOn: widget.bootstrap.capabilities.songRequestsEnabled,
            child: ReservationKeeper(
              isOn: widget.bootstrap.capabilities.reservationsEnabled,
              child: ChecklistKeeper(
                key: _inside,
                child: Builder(builder: _frame),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _frame(BuildContext context) {
    final session = context.watch<SessionCubit>().state;
    final isAdmin = session is SignedIn && session.session.role == .admin;
    final sections = [
      ..._forEveryone,
      if (widget.bootstrap.capabilities.reservationsEnabled) _reservations,
      if (widget.bootstrap.capabilities.songRequestsEnabled) _songs,
      if (widget.bootstrap.capabilities.aiAssistantEnabled) _assistant,
      if (widget.bootstrap.capabilities.triviaEnabled) _quiz,
      _settings,
      if (isAdmin) ..._forAdmins,
      if (isAdmin && widget.bootstrap.capabilities.eventsEnabled) _events,
      // Last, so that the others stay where they are when it appears.
      if (context.watch<FiscalReceiptsCubit>().state
          case FiscalReceiptsReady(:final all)
          when all.isOn ||
              all.receipts.isNotEmpty ||
              all.corrections.isNotEmpty ||
              // Nobody is thrown out after the last correction.
              _selected == _receipts.key)
        _receipts,
    ];
    // Someone who is no longer an admin starts again.
    final selected = max(
      sections.indexWhere((section) => section.key == _selected),
      0,
    );
    final active = sections[selected];
    return LayoutBuilder(
      builder: (context, constraints) {
        // A phone on its side has no height to spare, only width.
        final isLow =
            constraints.maxHeight < 480 && constraints.maxWidth >= 600;
        final hasRail = isLow || constraints.maxWidth >= 1024;
        final title = BesideVenueLogo(
          branding: widget.bootstrap.branding,
          child: Text(
            '${widget.bootstrap.branding.name} — ${context.staffText('Staff')}',
            key: const ValueKey('tavern_staff_title'),
            overflow: .ellipsis,
          ),
        );
        return Scaffold(
          key: const ValueKey('tavern_staff_scaffold'),
          appBar: AppBar(
            toolbarHeight: isLow ? 48 : null,
            title: isLow
                ? Row(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth / 2,
                        ),
                        child: title,
                      ),
                      Expanded(
                        // Not as large as the title.
                        child: DefaultTextStyle(
                          style: Theme.of(context).textTheme.bodyMedium!,
                          child: const SignedInBar(),
                        ),
                      ),
                    ],
                  )
                : title,
            bottom: isLow ? null : const SignedInBar(),
          ),
          body: Column(
            children: [
              if (active != _receipts)
                FiscalNotice(onOpen: () => _select(_receipts)),
              Expanded(
                child: Row(
                  children: [
                    if (hasRail)
                      NavigationRail(
                        key: const ValueKey('tavern_staff_rail'),
                        selectedIndex: selected,
                        onDestinationSelected: (index) =>
                            _select(sections[index]),
                        labelType: .all,
                        scrollable: true,
                        destinations: [
                          for (final section in sections)
                            NavigationRailDestination(
                              icon: _icon(section),
                              label: Text(context.staffText(section.label)),
                            ),
                        ],
                      ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: switch (active.key) {
                          'receipts' => const FiscalReceiptsScreen(),
                          'orders' => OrderBoardSection(
                            hasVenueCode:
                                widget.bootstrap.capabilities.venueCodeEnabled,
                            hasTakeaway:
                                widget.bootstrap.capabilities.takeawayEnabled,
                          ),
                          'floor' => FloorSection(
                            hasReservations: widget
                                .bootstrap
                                .capabilities
                                .reservationsEnabled,
                          ),
                          'reservations' => const StaffReservationsScreen(),
                          'bills' => const BillsScreen(),
                          'menu' => MenuEditing(
                            hasOptions: widget
                                .bootstrap
                                .capabilities
                                .itemOptionsEnabled,
                          ),
                          'shifts' => ShiftSchedule(
                            hasWeather:
                                widget.bootstrap.capabilities.weatherEnabled,
                          ),
                          'checklists' => ChecklistsScreen(isAdmin: isAdmin),
                          'recipes' => const RecipeSection(),
                          'songs' => const SongRequestsScreen(),
                          'stock' => const Stock(),
                          'assistant' => AssistantScreen(isAdmin: isAdmin),
                          'cash' => CashUp(
                            venueName: widget.bootstrap.branding.name,
                          ),
                          'tables' => TableEditing(
                            venueName: widget.bootstrap.branding.name,
                          ),
                          'staff' => const StaffAccounts(),
                          'statistics' => const Statistics(),
                          'events' => const EventPublishing(),
                          'quiz' => TriviaHosting(isAdmin: isAdmin),
                          'settings' => SettingsSection(
                            isAdmin: isAdmin,
                            onBrandingChanged: widget.onBrandingChanged,
                          ),
                          _ => Text(
                            context.staffText(active.label),
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: hasRail ? null : _bottomBar(sections, selected),
        );
      },
    );
  }
}

typedef _Section = ({String key, String label, IconData icon});

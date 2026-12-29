import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';
import 'package:tavern_venue/tavern_venue.dart';

import 'activity.dart';
import 'bill_closing.dart';
import 'cash_up.dart';
import 'checklists.dart';
import 'event_publishing.dart';
import 'feature_switching.dart';
import 'fiscal_receipts.dart';
import 'floor_section.dart';
import 'menu_editing.dart';
import 'order_board.dart';
import 'order_entry.dart';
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

  /// Where the menu with the other sections opens.
  final _more = GlobalKey();

  /// Keeps what is on the screen when song requests are turned on or off, which
  /// changes what is around it.
  final _inside = GlobalKey();

  /// How many buttons fit at the bottom of a phone.
  static const _maxButtons = 5;

  static const _forEveryone = <_Section>[
    (key: 'orders', label: 'Orders', icon: RealmIcons.receipt),
    (key: 'floor', label: 'Floor', icon: RealmIcons.map),
    (key: 'bills', label: 'Bills', icon: RealmIcons.cashRegister),
    (key: 'menu', label: 'Menu', icon: RealmIcons.forkKnife),
    (key: 'shifts', label: 'Shifts', icon: RealmIcons.calendarMonth),
    (key: 'checklists', label: 'Checklists', icon: RealmIcons.listChecks),
    (key: 'recipes', label: 'Recipes', icon: RealmIcons.bookOpen),
    (key: 'cash', label: 'Cash up', icon: RealmIcons.coins),
    (key: 'stock', label: 'Stock', icon: RealmIcons.package),
  ];

  /// Only if guests can ask for a table.
  static const _Section _reservations = (
    key: 'reservations',
    label: 'Reservations',
    icon: RealmIcons.armchair,
  );

  /// Only if the venue takes song requests.
  static const _Section _songs = (
    key: 'songs',
    label: 'Songs',
    icon: RealmIcons.musicNotes,
  );

  /// Only if the venue has a key for a language model.
  static const _Section _assistant = (
    key: 'assistant',
    label: 'Assistant',
    icon: RealmIcons.magicWand,
  );

  /// Only if the venue has a use for a quiz.
  static const _Section _quiz = (
    key: 'quiz',
    label: 'Quiz',
    icon: RealmIcons.question,
  );

  static const _Section _settings = (
    key: 'settings',
    label: 'Settings',
    icon: RealmIcons.sliders,
  );

  static const _forAdmins = <_Section>[
    (key: 'tables', label: 'Tables', icon: RealmIcons.picnicTable),
    (key: 'staff', label: 'Staff', icon: RealmIcons.usersThree),
    (key: 'statistics', label: 'Statistics', icon: RealmIcons.chartBar),
    (key: 'activity', label: 'Activity', icon: RealmIcons.scroll),
  ];

  /// Only if the venue publishes events.
  static const _Section _events = (
    key: 'events',
    label: 'Events',
    icon: RealmIcons.confetti,
  );

  /// Only if the till makes receipts, or has made some.
  static const _Section _receipts = (
    key: 'receipts',
    label: 'Receipts',
    icon: RealmIcons.receipt,
  );

  void _select(_Section section) => setState(() => _selected = section.key);

  static String _id(_Section section) => 'tavern_staff_nav_${section.key}';

  static Widget _icon(_Section section) => switch (section.key) {
    'orders' => OrdersIcon(icon: section.icon),
    'songs' => SongsIcon(icon: section.icon),
    'checklists' => ChecklistsIcon(icon: section.icon),
    'reservations' => ReservationsIcon(icon: section.icon),
    _ => Icon(section.icon),
  };

  /// The buttons at the bottom of a phone. What does not fit is behind "More".
  Widget _bottomBar(List<_Section> sections, int selected) {
    final direct = sections.length <= _maxButtons
        ? sections.length
        : _maxButtons - 1;
    return RealmNavBar(
      key: const ValueKey('tavern_staff_nav_bar'),
      selected: min(selected, direct),
      onSelected: (index) => index < direct
          ? _select(sections[index])
          : unawaited(_openMore(sections.skip(direct))),
      destinations: [
        for (final section in sections.take(direct))
          RealmDestination(
            identifier: _id(section),
            icon: _icon(section),
            label: context.staffText(section.label),
          ),
        if (direct < sections.length)
          RealmDestination(
            identifier: 'tavern_staff_nav_more',
            icon: MoreIcon(key: _more, hasSongs: sections.contains(_songs)),
            label: context.staffText('More'),
          ),
      ],
    );
  }

  Future<void> _openMore(Iterable<_Section> sections) async {
    final context = _more.currentContext!;
    // The menu lies above the page, where the counts are not known.
    final checklists = context.read<ChecklistsCubit>();
    final songs = sections.contains(_songs)
        ? context.read<SongRequestsCubit>()
        : null;
    final reservations = context.read<StaffReservationsCubit>();
    final choice = await showRealmMenu(
      context: context,
      options: [
        for (final section in sections)
          RealmOption(
            identifier: _id(section),
            key: ValueKey('tavern_staff_more_${section.key}'),
            value: section,
            icon: MultiBlocProvider(
              providers: [
                BlocProvider.value(value: checklists),
                if (songs != null) BlocProvider.value(value: songs),
                BlocProvider.value(value: reservations),
              ],
              child: _icon(section),
            ),
            child: Text(context.staffText(section.label)),
          ),
      ],
    );
    if (choice != null && mounted) {
      _select(choice.value);
    }
  }

  @override
  Widget build(BuildContext context) => FeatureFollower(
    onChanged: () => widget.onBrandingChanged(),
    child: OrderListener(
      child: BillKeeper(
        child: OrderEntryKeeper(
          child: FiscalKeeper(
            child: ReservationKeeper(
              child: SongKeeper(
                isOn: widget.bootstrap.capabilities.songRequestsEnabled,
                child: ChecklistKeeper(
                  key: _inside,
                  child: Builder(builder: _frame),
                ),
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
    // Guests can still come after the venue has turned reservations off.
    final hasReservations =
        widget.bootstrap.capabilities.reservationsEnabled ||
        context.select<StaffReservationsCubit, bool>(
          (cubit) => cubit.state.hasAny,
        );
    final sections = [
      ..._forEveryone,
      if (hasReservations) _reservations,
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
        return RealmPage(
          key: const ValueKey('tavern_staff_scaffold'),
          topBar: RealmTopBar(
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
                          style: context.texts.body,
                          child: const SignedInBar(),
                        ),
                      ),
                    ],
                  )
                : title,
            bottom: isLow ? null : const SignedInBar(),
          ),
          // A small phone has no room for it above the keyboard.
          bottomBar: hasRail || MediaQuery.viewInsetsOf(context).bottom > 0
              ? null
              : _bottomBar(sections, selected),
          child: Column(
            children: [
              if (active != _receipts)
                FiscalNotice(onOpen: () => _select(_receipts)),
              Expanded(
                child: Row(
                  children: [
                    if (hasRail)
                      RealmNavRail(
                        key: const ValueKey('tavern_staff_rail'),
                        selected: selected,
                        onSelected: (index) => _select(sections[index]),
                        destinations: [
                          for (final section in sections)
                            RealmDestination(
                              identifier: _id(section),
                              icon: _icon(section),
                              label: context.staffText(section.label),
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
                          'floor' => const FloorSection(),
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
                          'stock' => Stock(
                            venueName: widget.bootstrap.branding.name,
                          ),
                          'assistant' => AssistantScreen(isAdmin: isAdmin),
                          'cash' => CashUp(
                            venueName: widget.bootstrap.branding.name,
                          ),
                          'tables' => TableEditing(
                            venueName: widget.bootstrap.branding.name,
                          ),
                          'staff' => const StaffAccounts(),
                          'statistics' => const Statistics(),
                          'activity' => const Activity(),
                          'events' => const EventPublishing(),
                          'quiz' => TriviaHosting(isAdmin: isAdmin),
                          'settings' => SettingsSection(
                            isAdmin: isAdmin,
                            onBrandingChanged: widget.onBrandingChanged,
                          ),
                          _ => Text(
                            context.staffText(active.label),
                            style: context.texts.heading,
                          ),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

typedef _Section = ({String key, String label, IconData icon});

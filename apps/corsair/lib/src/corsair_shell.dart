import 'package:corsair_art/corsair_art.dart' show named;
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'patch_notes.dart';
import 'routes.dart';
import 'settings_page.dart';
import 'updates/app_updates.dart';

/// How wide a window is at least for a [RealmNavRail] instead of a
/// [RealmNavBar].
const double corsairMediumBreakpoint = 600;

/// What is around the pages that a tab leads to: the bar at the top, the tabs,
/// and the way back into a match.
class CorsairShell extends StatelessWidget {
  const CorsairShell({
    required this.branding,
    required this.words,
    required this.location,
    required this.onSelectTab,
    required this.onRejoin,
    required this.onOpenSettings,
    required this.child,
    super.key,
  });

  final AppBranding branding;
  final GameWords words;
  final String location;
  final void Function(CorsairTab tab) onSelectTab;

  /// Goes back into the player's own match that is still going on.
  final void Function(String matchId) onRejoin;
  final void Function(BuildContext context) onOpenSettings;
  final Widget child;

  static final List<RealmDestination> _destinations = [
    for (final tab in CorsairTab.values)
      RealmDestination(
        key: ValueKey('corsair_nav_${tab.key}'),
        identifier: 'corsair_nav_${tab.key}',
        icon: Icon(tab.icon),
        selectedIcon: Icon(tab.selectedIcon),
        label: tab.label,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final activeTab = CorsairTab.fromLocation(location);
    final selectedIndex = CorsairTab.values.indexOf(activeTab);
    final page = Column(
      crossAxisAlignment: .stretch,
      children: [
        const UpdateNotice(confirm: confirmLeavingDeck),
        // Not where it would take room from a deck or the catalog.
        if (location == CorsairRoutes.lobby) PatchNotesNotice(words: words),
        TournamentNotice(
          shownId: location.startsWith('${CorsairRoutes.tournaments}/')
              ? Uri.parse(location).pathSegments.last
              : null,
          onOpen: (id) => context.go(CorsairRoutes.tournament(id)),
        ),
        // The lobby has its own, which scrolls away with the page.
        if (location != CorsairRoutes.lobby)
          BlocSelector<LobbyCubit, LobbyState, ActiveMatchSummaryDto?>(
            selector: (state) => state is LobbyReady ? state.activeMatch : null,
            builder: (_, match) => match == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: ActiveMatchRejoinBanner(
                      activeMatch: match,
                      onRejoin: onRejoin,
                    ),
                  ),
          ),
        Expanded(key: const ValueKey('corsair_shell_page'), child: child),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= corsairMediumBreakpoint;
        return RealmPage(
          key: const ValueKey('corsair_shell_scaffold'),
          topBar: RealmTopBar(
            title: Text(
              branding.name,
              key: const ValueKey('corsair_app_title'),
            ),
            actions: [
              if (musicOpener(context) case final onOpen?)
                named(
                  'corsair_music_button',
                  (key) => RealmIconButton(
                    key: key,
                    tooltip: 'Music',
                    onPressed: () => onOpen(context),
                    icon: const Icon(RealmIcons.musicNotes),
                  ),
                ),
              Semantics(
                identifier: 'corsair_settings_button',
                child: RealmIconButton(
                  key: const ValueKey('corsair_settings_button'),
                  tooltip: 'Settings',
                  onPressed: () => onOpenSettings(context),
                  icon: const Icon(RealmIcons.settings),
                ),
              ),
            ],
          ),
          bottomBar: useRail
              ? null
              : RealmNavBar(
                  key: const ValueKey('corsair_nav_bar'),
                  destinations: _destinations,
                  selected: selectedIndex,
                  onSelected: (index) => onSelectTab(CorsairTab.values[index]),
                ),
          child: useRail
              ? Row(
                  crossAxisAlignment: .stretch,
                  children: [
                    RealmNavRail(
                      key: const ValueKey('corsair_nav_rail'),
                      destinations: _destinations,
                      selected: selectedIndex,
                      onSelected: (index) =>
                          onSelectTab(CorsairTab.values[index]),
                    ),
                    Expanded(child: page),
                  ],
                )
              : page,
        );
      },
    );
  }
}

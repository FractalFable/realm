import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/lobby_cubit.dart';
import '../cubit/lobby_state.dart';
import 'create_room_dialog.dart';
import 'lobby_live_sections.dart';
import 'play_card.dart';

/// Material 3 expanded-window breakpoint for two-column lobby layout.
const double _expandedBreakpoint = 840;

extension on CardCatalog {
  bool allows(SavedDeckDto deck) => validateDeck(
    DeckList(name: deck.name, leaderId: deck.leaderId, mainDeck: deck.mainDeck),
    this,
  ).isEmpty;
}

/// Whether the player can play against other people now.
enum LobbyAccess {
  /// The app does not know yet if somebody is signed in.
  checking,

  /// Nobody is signed in, so only solo play works.
  signedOut,

  /// The server cannot be reached, so only solo play works.
  offline,

  /// Rooms, the queue, and everything else is there.
  signedIn,
}

/// Responsive multiplayer lobby for Corsair rooms, matchmaking, and replays.
///
/// Expects a [LobbyCubit] provided above it in the widget tree.
class CorsairLobbyScreen extends StatefulWidget {
  /// Creates a [CorsairLobbyScreen].
  const CorsairLobbyScreen({
    required this.availableDecks,
    required this.onOpenMatch,
    required this.onOpenReplay,
    required this.catalog,
    this.onOpenDeckBuilder,
    this.onPlaySolo,
    this.onSoloSetup,
    this.onPlayGoldfish,
    this.onContinueSolo,
    this.onContinueGoldfish,
    this.onReviewMatches,
    this.onOpenResults,
    this.soloModes = const [],
    this.onOpenSignIn,
    this.onReconnect,
    this.access = .signedIn,
    super.key,
  });

  /// Player's saved decks; only decks with [SavedDeckDto.isValid] can be used
  /// for matchmaking and multiplayer rooms.
  final List<SavedDeckDto> availableDecks;

  /// Invoked when entering a live match as a player or spectator.
  final void Function(String matchId) onOpenMatch;

  /// Invoked when a replay payload has been fetched and is ready to play back.
  final void Function(MatchReplayResponse replay) onOpenReplay;

  /// Optional navigation callback to open the deck builder.
  final VoidCallback? onOpenDeckBuilder;

  /// Launches a match against the bot at once. This and the other ways to play
  /// alone get the chosen deck, or `null` if no deck is ready to play.
  final void Function(SavedDeckDto? deck)? onPlaySolo;

  /// Lets the player choose the bot and its deck first.
  final void Function(SavedDeckDto? deck)? onSoloSetup;

  /// Opens a table without an opponent.
  final void Function(SavedDeckDto? deck)? onPlayGoldfish;

  /// Goes on with the unfinished solo match, or `null` if there is none.
  final VoidCallback? onContinueSolo;

  /// Goes on with the unfinished practice, or `null` if there is none.
  final VoidCallback? onContinueGoldfish;

  /// Shows the matches against the bot that were played, or `null` if nothing
  /// was played yet.
  final VoidCallback? onReviewMatches;

  /// Shows how often the player won, or `null` if there is nothing to show yet.
  final VoidCallback? onOpenResults;

  /// More to play alone, next to [onPlaySolo].
  final List<SoloMode> soloModes;

  /// Looks for the server again, for [LobbyAccess.offline].
  final VoidCallback? onReconnect;

  /// Opens the page to sign in, for [LobbyAccess.signedOut].
  final VoidCallback? onOpenSignIn;

  /// Whether the player can play online.
  final LobbyAccess access;

  /// Tells which [availableDecks] can be played, and names their Leaders.
  final CardCatalog catalog;

  @override
  State<CorsairLobbyScreen> createState() => _CorsairLobbyScreenState();
}

class _CorsairLobbyScreenState extends State<CorsairLobbyScreen> {
  final _codeController = TextEditingController();
  QueueMode _selectedMode = .casual;
  String? _lastOpenedMatchId;

  List<SavedDeckDto> get _validDecks => [
    for (final deck in widget.availableDecks)
      if (deck.isValid && widget.catalog.allows(deck)) deck,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _syncStateWithProps(context.read<LobbyCubit>().state);
    });
  }

  @override
  void didUpdateWidget(covariant CorsairLobbyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _syncSelectedDeck(context.read<LobbyCubit>().state);
    });
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _syncStateWithProps(LobbyState state) {
    _syncSelectedDeck(state);
    _handleActiveMatch(state);
  }

  void _syncSelectedDeck(LobbyState state) {
    if (state is! LobbyReady) {
      return;
    }
    final valid = _validDecks;
    if (valid.isEmpty) {
      return;
    }
    final current = state.selectedDeckId;
    if (current == null || !valid.any((deck) => deck.id == current)) {
      context.read<LobbyCubit>().selectDeck(valid.first.id);
    }
  }

  void _handleActiveMatch(LobbyState state) {
    if (state is! LobbyReady) {
      return;
    }
    final matchId = state.activeMatchId;
    if (matchId == null || _lastOpenedMatchId == matchId) {
      return;
    }
    _lastOpenedMatchId = matchId;
    context.read<LobbyCubit>().clearActiveMatch();
    widget.onOpenMatch(matchId);
  }

  Future<void> _openCreateRoomDialog() async {
    final draft = await showCreateRoomDialog(context);
    if (draft == null || !mounted) {
      return;
    }
    await context.read<LobbyCubit>().createRoom(
      title: draft.title,
      visibility: draft.visibility,
      allowSpectators: draft.allowSpectators,
    );
  }

  Future<void> _joinByCode() async {
    final code = _codeController.text.trim().toUpperCase();
    final joined = await context.read<LobbyCubit>().joinByCode(code);
    if (joined != null && mounted) {
      _codeController.clear();
    }
  }

  Future<void> _watchReplay(String matchId) async {
    final replay = await context.read<LobbyCubit>().loadReplay(matchId);
    if (replay != null && mounted) {
      widget.onOpenReplay(replay);
    }
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<LobbyCubit, LobbyState>(
    listener: (context, state) {
      _syncSelectedDeck(state);
      _handleActiveMatch(state);
    },
    builder: (context, state) => _buildPage(context, state, switch (state) {
      LobbyLoading() => Center(
        key: const ValueKey('corsair_lobby_loading'),
        child: Semantics(
          label: 'Loading multiplayer lobby',
          child: const RealmSpinner(),
        ),
      ),
      LobbyFailure(:final message) => Center(
        key: const ValueKey('corsair_lobby_failure'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: .min,
              spacing: 16,
              children: [
                Icon(
                  RealmIcons.cloudSlash,
                  size: 48,
                  color: context.colors.danger,
                ),
                Text(message, textAlign: .center, style: context.texts.body),
                RealmButton.outline(
                  key: const ValueKey('corsair_lobby_retry_button'),
                  onPressed: () => unawaited(context.read<LobbyCubit>().load()),
                  icon: const Icon(RealmIcons.refresh),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
      final LobbyReady ready => _buildReady(context, ready),
    }),
  );

  /// The ways to play, then [online]. Solo play is there in every [state].
  Widget _buildPage(BuildContext context, LobbyState state, Widget online) {
    final decks = _validDecks;
    final ready = state is LobbyReady ? state : null;
    final deck =
        decks.where((deck) => deck.id == ready?.selectedDeckId).firstOrNull ??
        decks.firstOrNull;
    VoidCallback? withDeck(void Function(SavedDeckDto? deck)? play) =>
        play == null ? null : () => play(deck);

    final ways = [
      if (withDeck(widget.onPlaySolo) case final onPlaySolo?)
        SoloPlayCard(
          onPlaySolo: onPlaySolo,
          onSoloSetup: withDeck(widget.onSoloSetup),
          onPlayGoldfish: withDeck(widget.onPlayGoldfish),
          onContinueSolo: widget.onContinueSolo,
          onContinueGoldfish: widget.onContinueGoldfish,
          onReviewMatches: widget.onReviewMatches,
          modes: widget.soloModes,
        ),
      if (widget.access == .signedOut)
        PlayWayCard(
          icon: RealmIcons.usersThree,
          title: 'Online',
          hint:
              'Playing against other people needs an account. It also gives '
              'you rooms, ranked matches, and replays.',
          children: [
            Semantics(
              identifier: 'corsair_lobby_sign_in_button',
              child: RealmButton.soft(
                key: const ValueKey('corsair_lobby_sign_in_button'),
                onPressed: widget.onOpenSignIn,
                icon: const Icon(RealmIcons.signIn),
                child: const Text('Sign in to play online'),
              ),
            ),
          ],
        )
      else if (widget.access == .offline)
        PlayWayCard(
          icon: RealmIcons.cloudSlash,
          title: 'Online',
          hint:
              'The server cannot be reached. Solo play and your decks work '
              'without it.',
          children: [
            Semantics(
              identifier: 'corsair_lobby_reconnect_button',
              child: RealmButton.soft(
                key: const ValueKey('corsair_lobby_reconnect_button'),
                onPressed: widget.onReconnect,
                icon: const Icon(RealmIcons.refresh),
                child: const Text('Try again'),
              ),
            ),
          ],
        )
      else if (widget.access == .signedIn && ready != null)
        _buildMatchmakingCard(
          context,
          state: ready,
          hasValidDeck: deck != null,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final edge = constraints.maxWidth >= _expandedBreakpoint ? 24.0 : 16.0;
        final isWide =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(540);
        return SingleChildScrollView(
          key: const ValueKey('corsair_lobby_scroll'),
          padding: EdgeInsets.fromLTRB(edge, 12, edge, edge),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: [
              if (ready?.activeMatch case final activeMatch?)
                ActiveMatchRejoinBanner(
                  activeMatch: activeMatch,
                  onRejoin: widget.onOpenMatch,
                ),
              if (ready?.errorMessage case final message?)
                _buildErrorBanner(context, message),
              _buildDeckSelectorCard(
                context,
                state: ready,
                validDecks: decks,
                effectiveDeckId: deck?.id,
              ),
              if (isWide && ways.length > 1)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: .stretch,
                    spacing: 16,
                    children: [for (final way in ways) Expanded(child: way)],
                  ),
                )
              else
                ...ways,
              if (widget.access != .offline) ...[
                _buildHeader(context, ready),
                online,
              ],
            ],
          ),
        );
      },
    );
  }

  /// Without an account, the sections that would only fail are not there.
  Widget _buildReady(BuildContext context, LobbyReady state) {
    final isSignedIn = widget.access == .signedIn;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isExpanded = constraints.maxWidth >= _expandedBreakpoint - 48;
        final roomsSection = isSignedIn
            ? _buildRoomsSection(
                context,
                state: state,
                hasValidDeck: _validDecks.isNotEmpty,
              )
            : null;
        final liveMatchesSection = LiveMatchesSection(
          matches: state.liveMatches,
          onSpectate: widget.onOpenMatch,
          isSignedIn: isSignedIn,
        );
        final leaderboardSection = LeaderboardSection(
          entries: state.leaderboard,
          mode: state.leaderboardMode,
          loading: state.leaderboardLoading,
          onSelectMode: (mode) =>
              unawaited(context.read<LobbyCubit>().loadLeaderboard(mode)),
        );
        final replaysSection = isSignedIn
            ? _buildReplaysSection(context, state)
            : null;

        Widget column(List<Widget> children, {Key? key}) => Column(
          key: key,
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: children,
        );
        if (!isExpanded) {
          return column(key: const ValueKey('corsair_lobby_compact_layout'), [
            ?roomsSection,
            liveMatchesSection,
            leaderboardSection,
            ?replaysSection,
          ]);
        }
        return Row(
          key: const ValueKey('corsair_lobby_expanded_layout'),
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            Expanded(child: column([leaderboardSection, ?replaysSection])),
            Expanded(child: column([?roomsSection, liveMatchesSection])),
          ],
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, LobbyReady? state) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text('Multiplayer Lobby', style: context.texts.heading),
        ),
      ),
      if (widget.access == .signedIn)
        RealmIconButton(
          key: const ValueKey('corsair_lobby_refresh_button'),
          tooltip: 'Refresh lobby',
          onPressed: state == null || state.busy
              ? null
              : () => unawaited(context.read<LobbyCubit>().load()),
          icon: const Icon(RealmIcons.refresh),
        ),
    ],
  );

  Widget _buildErrorBanner(BuildContext context, String message) {
    final colors = context.colors;
    return Semantics(
      liveRegion: true,
      label: 'Lobby error',
      child: DecoratedBox(
        key: const ValueKey('corsair_lobby_error_banner'),
        decoration: BoxDecoration(
          color: colors.dangerSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              Icon(RealmIcons.warningCircle, color: colors.onDangerSoft),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: colors.onDangerSoft),
                ),
              ),
              RealmIconButton(
                key: const ValueKey('corsair_lobby_dismiss_error_button'),
                tooltip: 'Dismiss error',
                color: colors.onDangerSoft,
                onPressed: () => context.read<LobbyCubit>().clearError(),
                icon: const Icon(RealmIcons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeckSelectorCard(
    BuildContext context, {
    required LobbyReady? state,
    required List<SavedDeckDto> validDecks,
    required String? effectiveDeckId,
  }) {
    return RealmCard(
      key: const ValueKey('corsair_lobby_deck_card'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 4,
          children: [
            Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text('Play', style: context.texts.title),
                ),
                Wrap(
                  children: [
                    if (widget.onOpenResults != null)
                      Semantics(
                        identifier: 'corsair_lobby_results_button',
                        child: RealmButton.quiet(
                          key: const ValueKey('corsair_lobby_results_button'),
                          onPressed: widget.onOpenResults,
                          icon: const Icon(RealmIcons.chartBar),
                          child: const Text('Win Rates'),
                        ),
                      ),
                    if (widget.onOpenDeckBuilder != null)
                      Semantics(
                        identifier: 'corsair_lobby_deck_builder_button',
                        child: RealmButton.quiet(
                          key: const ValueKey(
                            'corsair_lobby_deck_builder_button',
                          ),
                          onPressed: widget.onOpenDeckBuilder,
                          icon: const Icon(RealmIcons.cards),
                          child: const Text('Deck Builder'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (validDecks.isEmpty)
              Row(
                key: const ValueKey('corsair_lobby_no_valid_deck'),
                spacing: 12,
                children: [
                  Icon(RealmIcons.warning, color: context.colors.danger),
                  Expanded(
                    child: Text(
                      'You have no complete deck yet. Solo matches use a '
                      'starter deck. To play online, build a legal deck '
                      'of ${widget.catalog.rules.deckSizeLabel} cards.',
                      style: context.texts.body,
                    ),
                  ),
                ],
              )
            else
              RealmSelect(
                key: const ValueKey('corsair_lobby_deck_dropdown'),
                label: 'Your deck',
                value: effectiveDeckId,
                options: [
                  for (final deck in validDecks)
                    RealmOption(
                      value: deck.id,
                      child: DeckLabel(
                        words: widget.catalog.words,
                        deck: deck,
                        leader: widget.catalog[deck.leaderId],
                      ),
                    ),
                ],
                onChanged:
                    state == null || state.busy || state.queueStatus.inQueue
                    ? null
                    : context.read<LobbyCubit>().selectDeck,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMatchmakingCard(
    BuildContext context, {
    required LobbyReady state,
    required bool hasValidDeck,
  }) {
    final queue = state.queueStatus;
    final activeMode = queue.inQueue
        ? (queue.mode ?? _selectedMode)
        : _selectedMode;

    return RealmCard(
      key: const ValueKey('corsair_lobby_matchmaking_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            const PlayWayTitle(icon: RealmIcons.usersThree, title: 'Online'),
            Text(
              'Matchmaking finds another player for you.',
              style: context.texts.small,
            ),
            Semantics(
              label: 'Matchmaking queue mode',
              child: RealmSegments<QueueMode>(
                key: const ValueKey('corsair_lobby_queue_mode'),
                segments: const [
                  RealmSegment<QueueMode>(
                    value: .casual,
                    child: Text('Casual'),
                    icon: Icon(RealmIcons.compass),
                  ),
                  RealmSegment<QueueMode>(
                    value: .ranked,
                    child: Text('Ranked'),
                    icon: Icon(RealmIcons.trophy),
                  ),
                ],
                selected: activeMode,
                onSelected: queue.inQueue || state.busy
                    ? null
                    : (selection) => setState(() => _selectedMode = selection),
              ),
            ),
            if (queue.inQueue) ...[
              Semantics(
                liveRegion: true,
                label: 'Searching for opponent',
                child: Row(
                  key: const ValueKey('corsair_lobby_searching_status'),
                  spacing: 12,
                  children: [
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: RealmSpinner(),
                    ),
                    Expanded(
                      child: Text(
                        'Searching for a ${_modeLabel(activeMode)} opponent...',
                        style: context.texts.body,
                      ),
                    ),
                  ],
                ),
              ),
              Semantics(
                label: 'Cancel matchmaking queue',
                child: RealmButton.outline(
                  key: const ValueKey('corsair_lobby_cancel_queue_button'),
                  onPressed: state.busy
                      ? null
                      : () =>
                            unawaited(context.read<LobbyCubit>().cancelQueue()),
                  icon: const Icon(RealmIcons.xCircle),
                  child: const Text('Cancel Queue'),
                ),
              ),
            ] else
              Semantics(
                label: 'Enter matchmaking queue',
                child: RealmButton.soft(
                  key: const ValueKey('corsair_lobby_enqueue_button'),
                  onPressed: state.busy || !hasValidDeck
                      ? null
                      : () => unawaited(
                          context.read<LobbyCubit>().enqueue(_selectedMode),
                        ),
                  icon: const Icon(RealmIcons.play),
                  child: Text('Find ${_modeLabel(_selectedMode)} Match'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomsSection(
    BuildContext context, {
    required LobbyReady state,
    required bool hasValidDeck,
  }) {
    final hostedRoomId = context.read<LobbyCubit>().hostedRoomId;

    return RealmCard(
      key: const ValueKey('corsair_lobby_rooms_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('Rooms', style: context.texts.name),
                Semantics(
                  label: 'Create room',
                  child: RealmButton.outline(
                    key: const ValueKey('corsair_lobby_create_room_button'),
                    onPressed: state.busy || !hasValidDeck
                        ? null
                        : () => unawaited(_openCreateRoomDialog()),
                    icon: const Icon(RealmIcons.add),
                    child: const Text('Create Room'),
                  ),
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Semantics(
                    label: '6-character room code',
                    child: RealmTextField(
                      key: const ValueKey('corsair_lobby_code_field'),
                      controller: _codeController,
                      label: 'Join by 6-char code',
                      hint: 'HARBOR',
                      textCapitalization: .characters,
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(6),
                        FilteringTextInputFormatter.allow(
                          RegExp('[A-Za-z0-9]'),
                        ),
                      ],
                      onSubmitted: (_) {
                        if (!state.busy && hasValidDeck) {
                          unawaited(_joinByCode());
                        }
                      },
                    ),
                  ),
                ),
                Semantics(
                  label: 'Join room by code',
                  child: RealmButton.soft(
                    key: const ValueKey('corsair_lobby_join_code_button'),
                    onPressed: state.busy || !hasValidDeck
                        ? null
                        : () => unawaited(_joinByCode()),
                    child: const Text('Join'),
                  ),
                ),
              ],
            ),
            if (state.rooms.isEmpty)
              Text(
                'No open rooms right now.',
                key: const ValueKey('corsair_lobby_rooms_empty'),
                style: context.texts.small,
              )
            else
              Column(
                crossAxisAlignment: .stretch,
                spacing: 8,
                children: [
                  for (final room in state.rooms)
                    _buildRoomRow(
                      context,
                      room: room,
                      busy: state.busy,
                      hasValidDeck: hasValidDeck,
                      isHosted: hostedRoomId == room.id,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomRow(
    BuildContext context, {
    required RoomSummaryDto room,
    required bool busy,
    required bool hasValidDeck,
    required bool isHosted,
  }) {
    final colors = context.colors;
    final playersText = room.guestHandle == null
        ? 'Host: ${room.hostHandle}'
        : '${room.hostHandle} vs ${room.guestHandle}';

    return DecoratedBox(
      key: ValueKey('corsair_lobby_room_${room.id}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  room.title,
                  style: context.texts.name,
                  overflow: .ellipsis,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _StatusChip(label: room.code),
                    _StatusChip(
                      label: room.visibility == .publicRoom
                          ? 'Public'
                          : 'Private',
                    ),
                    _StatusChip(label: _roomStatusLabel(room.status)),
                  ],
                ),
              ],
            ),
            Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(
                  playersText,
                  style: context.texts.small.copyWith(color: colors.inkSoft),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (room.status == .waiting && isHosted)
                      Semantics(
                        label: 'Leave room ${room.title}',
                        child: RealmButton.outline(
                          key: ValueKey('corsair_lobby_leave_room_${room.id}'),
                          onPressed: busy
                              ? null
                              : () => unawaited(
                                  context.read<LobbyCubit>().leaveRoom(room.id),
                                ),
                          child: const Text('Leave'),
                        ),
                      ),
                    if (room.status == .waiting && !isHosted)
                      Semantics(
                        label: 'Join room ${room.title}',
                        child: RealmButton.soft(
                          key: ValueKey('corsair_lobby_join_room_${room.id}'),
                          onPressed: busy || !hasValidDeck
                              ? null
                              : () => unawaited(
                                  context.read<LobbyCubit>().joinByCode(
                                    room.code,
                                  ),
                                ),
                          child: const Text('Join'),
                        ),
                      ),
                    if (room.status == .active &&
                        room.allowSpectators &&
                        room.matchId != null)
                      Semantics(
                        label: 'Spectate room ${room.title}',
                        child: RealmButton.outline(
                          key: ValueKey(
                            'corsair_lobby_spectate_room_${room.id}',
                          ),
                          onPressed: () => widget.onOpenMatch(room.matchId!),
                          icon: const Icon(RealmIcons.eye),
                          child: const Text('Spectate'),
                        ),
                      ),
                    if (room.status == .active && !room.allowSpectators)
                      Text(
                        'Spectators Off',
                        style: context.texts.small.copyWith(
                          color: colors.inkSoft,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplaysSection(BuildContext context, LobbyReady state) {
    return RealmCard(
      key: const ValueKey('corsair_lobby_replays_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Text('Recent Replays', style: context.texts.name),
            if (state.replays.isEmpty)
              Text(
                'No completed matches yet.',
                key: const ValueKey('corsair_lobby_replays_empty'),
                style: context.texts.small,
              )
            else
              Column(
                crossAxisAlignment: .stretch,
                spacing: 8,
                children: [
                  for (final replay in state.replays)
                    _buildReplayRow(context, replay: replay, busy: state.busy),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplayRow(
    BuildContext context, {
    required ReplaySummaryDto replay,
    required bool busy,
  }) {
    final colors = context.colors;
    final winnerText = switch (replay.winnerSeat) {
      .p1 => 'Winner: ${replay.p1Handle}',
      .p2 => 'Winner: ${replay.p2Handle}',
      null => 'No winner',
    };
    final actionText = replay.actionCount == 1
        ? '1 action'
        : '${replay.actionCount} actions';
    final detailText =
        '$winnerText · ${_endReasonLabel(replay.endReason)} · $actionText';

    return DecoratedBox(
      key: ValueKey('corsair_lobby_replay_${replay.matchId}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: .start,
              spacing: 4,
              children: [
                Text(
                  '${replay.p1Handle} vs ${replay.p2Handle}',
                  style: context.texts.name,
                ),
                Text(
                  detailText,
                  style: context.texts.small.copyWith(color: colors.inkSoft),
                ),
              ],
            ),
            Semantics(
              label: 'Watch replay ${replay.p1Handle} vs ${replay.p2Handle}',
              child: RealmButton.outline(
                key: ValueKey('corsair_lobby_watch_replay_${replay.matchId}'),
                onPressed: busy
                    ? null
                    : () => unawaited(_watchReplay(replay.matchId)),
                icon: const Icon(RealmIcons.arrowCounterClockwise),
                child: const Text('Watch Replay'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _modeLabel(QueueMode mode) => switch (mode) {
    .casual => 'Casual',
    .ranked => 'Ranked',
  };

  static String _roomStatusLabel(RoomStatus status) => switch (status) {
    .waiting => 'Waiting',
    .active => 'Active',
    .finished => 'Finished',
  };

  String _endReasonLabel(EndReason? reason) => switch (reason) {
    .zeroLifeDamage => 'Zero ${widget.catalog.words.life}',
    .deckOut => 'Deck Out',
    .concede => 'Conceded',
    .disconnectForfeit => 'Disconnect Forfeit',
    .effect => 'Won by a card',
    .timeLimit => 'Out of Time',
    null => 'Ended early',
  };
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.leafSoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          label,
          style: context.texts.tiny.copyWith(color: colors.onLeafSoft),
        ),
      ),
    );
  }
}

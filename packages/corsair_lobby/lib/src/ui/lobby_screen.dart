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

/// Material 3 expanded-window breakpoint for two-column lobby layout.
const double _expandedBreakpoint = 840;

/// Responsive multiplayer lobby for Corsair rooms, matchmaking, and replays.
///
/// Expects a [LobbyCubit] provided above it in the widget tree.
class CorsairLobbyScreen extends StatefulWidget {
  /// Creates a [CorsairLobbyScreen].
  const CorsairLobbyScreen({
    required this.availableDecks,
    required this.onOpenMatch,
    required this.onOpenReplay,
    this.onOpenDeckBuilder,
    this.onPlaySolo,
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

  /// Optional navigation callback to launch a solo match against the bot.
  final VoidCallback? onPlaySolo;

  @override
  State<CorsairLobbyScreen> createState() => _CorsairLobbyScreenState();
}

class _CorsairLobbyScreenState extends State<CorsairLobbyScreen> {
  final _codeController = TextEditingController();
  QueueMode _selectedMode = .casual;
  String? _lastOpenedMatchId;

  List<SavedDeckDto> get _validDecks => [
    for (final deck in widget.availableDecks)
      if (deck.isValid) deck,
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
    builder: (context, state) => switch (state) {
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
                RealmButton(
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
    },
  );

  Widget _buildReady(BuildContext context, LobbyReady state) {
    final validDecks = _validDecks;
    final effectiveDeckId =
        validDecks.any((deck) => deck.id == state.selectedDeckId)
        ? state.selectedDeckId
        : (validDecks.isEmpty ? null : validDecks.first.id);
    final hasValidDeck = effectiveDeckId != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isExpanded = constraints.maxWidth >= _expandedBreakpoint;
        final header = _buildHeader(context, state);
        final deckCard = _buildDeckSelectorCard(
          context,
          state: state,
          validDecks: validDecks,
          effectiveDeckId: effectiveDeckId,
        );
        final errorBanner = state.errorMessage == null
            ? null
            : _buildErrorBanner(context, state.errorMessage!);
        final rejoinBanner = state.activeMatch == null
            ? null
            : ActiveMatchRejoinBanner(
                activeMatch: state.activeMatch!,
                onRejoin: widget.onOpenMatch,
              );
        final matchmakingCard = _buildMatchmakingCard(
          context,
          state: state,
          hasValidDeck: hasValidDeck,
        );
        final roomsSection = _buildRoomsSection(
          context,
          state: state,
          hasValidDeck: hasValidDeck,
        );
        final liveMatchesSection = LiveMatchesSection(
          matches: state.liveMatches,
          onSpectate: widget.onOpenMatch,
        );
        final leaderboardSection = LeaderboardSection(
          entries: state.leaderboard,
          mode: state.leaderboardMode,
          loading: state.leaderboardLoading,
          onSelectMode: (mode) =>
              unawaited(context.read<LobbyCubit>().loadLeaderboard(mode)),
        );
        final replaysSection = _buildReplaysSection(context, state);

        return SingleChildScrollView(
          key: const ValueKey('corsair_lobby_scroll'),
          padding: EdgeInsets.all(isExpanded ? 24 : 16),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: [
              header,
              ?errorBanner,
              ?rejoinBanner,
              deckCard,
              if (isExpanded)
                Row(
                  key: const ValueKey('corsair_lobby_expanded_layout'),
                  crossAxisAlignment: .start,
                  spacing: 16,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: 16,
                        children: [
                          matchmakingCard,
                          leaderboardSection,
                          replaysSection,
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 7,
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: 16,
                        children: [roomsSection, liveMatchesSection],
                      ),
                    ),
                  ],
                )
              else
                Column(
                  key: const ValueKey('corsair_lobby_compact_layout'),
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  children: [
                    matchmakingCard,
                    roomsSection,
                    liveMatchesSection,
                    leaderboardSection,
                    replaysSection,
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, LobbyReady state) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 12,
    runSpacing: 8,
    children: [
      Text('Multiplayer Lobby', style: context.texts.heading),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: .center,
        children: [
          if (widget.onPlaySolo != null)
            Semantics(
              label: 'Play solo against bot',
              child: RealmButton.outline(
                key: const ValueKey('corsair_lobby_play_solo_button'),
                onPressed: widget.onPlaySolo,
                icon: const Icon(RealmIcons.robot),
                child: const Text('Play Solo'),
              ),
            ),
          Semantics(
            label: 'Refresh lobby',
            child: RealmIconButton(
              key: const ValueKey('corsair_lobby_refresh_button'),
              tooltip: 'Refresh lobby',
              onPressed: state.busy
                  ? null
                  : () => unawaited(context.read<LobbyCubit>().load()),
              icon: const Icon(RealmIcons.refresh),
            ),
          ),
        ],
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
    required LobbyReady state,
    required List<SavedDeckDto> validDecks,
    required String? effectiveDeckId,
  }) {
    return RealmCard(
      key: const ValueKey('corsair_lobby_deck_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('Active Deck', style: context.texts.name),
                if (widget.onOpenDeckBuilder != null)
                  Semantics(
                    label: 'Open deck builder',
                    child: RealmButton.quiet(
                      key: const ValueKey('corsair_lobby_deck_builder_button'),
                      onPressed: widget.onOpenDeckBuilder,
                      icon: const Icon(RealmIcons.cards),
                      child: const Text('Deck Builder'),
                    ),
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
                      'No valid deck available. Build a legal 50-card deck to '
                      'queue or join rooms.',
                      style: context.texts.body,
                    ),
                  ),
                ],
              )
            else
              RealmSelect(
                key: const ValueKey('corsair_lobby_deck_dropdown'),
                label: 'Battle deck',
                value: effectiveDeckId,
                options: [
                  for (final deck in validDecks)
                    RealmOption(
                      value: deck.id,
                      child: Text('${deck.name} (${deck.leaderId})'),
                    ),
                ],
                onChanged: state.busy || state.queueStatus.inQueue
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
          spacing: 16,
          children: [
            Text('Matchmaking', style: context.texts.name),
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
                child: RealmButton(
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
                  child: RealmButton(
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
              Padding(
                key: const ValueKey('corsair_lobby_rooms_empty'),
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No open or active rooms right now. Create a room or join '
                  'with a 6-character code.',
                  style: context.texts.body.copyWith(
                    color: context.colors.inkSoft,
                  ),
                ),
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
              Padding(
                key: const ValueKey('corsair_lobby_replays_empty'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No completed matches yet.',
                  style: context.texts.body.copyWith(
                    color: context.colors.inkSoft,
                  ),
                ),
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
      null => 'In Progress',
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

  static String _endReasonLabel(EndReason? reason) => switch (reason) {
    .zeroLifeDamage => 'Zero Life',
    .deckOut => 'Deck Out',
    .concede => 'Conceded',
    .disconnectForfeit => 'Disconnect Forfeit',
    null => 'Completed',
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

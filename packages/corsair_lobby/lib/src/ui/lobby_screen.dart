import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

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
          child: const CircularProgressIndicator(),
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
                  Icons.cloud_off_outlined,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                Text(
                  message,
                  textAlign: .center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                FilledButton.icon(
                  key: const ValueKey('corsair_lobby_retry_button'),
                  onPressed: () => unawaited(context.read<LobbyCubit>().load()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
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
      Text(
        'Multiplayer Lobby',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: .center,
        children: [
          if (widget.onPlaySolo != null)
            Semantics(
              label: 'Play solo against bot',
              child: OutlinedButton.icon(
                key: const ValueKey('corsair_lobby_play_solo_button'),
                onPressed: widget.onPlaySolo,
                icon: const Icon(Icons.smart_toy_outlined),
                label: const Text('Play Solo'),
              ),
            ),
          Semantics(
            label: 'Refresh lobby',
            child: IconButton(
              key: const ValueKey('corsair_lobby_refresh_button'),
              tooltip: 'Refresh lobby',
              onPressed: state.busy
                  ? null
                  : () => unawaited(context.read<LobbyCubit>().load()),
              icon: const Icon(Icons.refresh),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _buildErrorBanner(BuildContext context, String message) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      label: 'Lobby error',
      child: Material(
        key: const ValueKey('corsair_lobby_error_banner'),
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              Icon(Icons.error_outline, color: scheme.onErrorContainer),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
              IconButton(
                key: const ValueKey('corsair_lobby_dismiss_error_button'),
                tooltip: 'Dismiss error',
                color: scheme.onErrorContainer,
                onPressed: () => context.read<LobbyCubit>().clearError(),
                icon: const Icon(Icons.close),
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
    final theme = Theme.of(context);
    return Card(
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
                Text('Active Deck', style: theme.textTheme.titleMedium),
                if (widget.onOpenDeckBuilder != null)
                  Semantics(
                    label: 'Open deck builder',
                    child: TextButton.icon(
                      key: const ValueKey('corsair_lobby_deck_builder_button'),
                      onPressed: widget.onOpenDeckBuilder,
                      icon: const Icon(Icons.style_outlined),
                      label: const Text('Deck Builder'),
                    ),
                  ),
              ],
            ),
            if (validDecks.isEmpty)
              Row(
                key: const ValueKey('corsair_lobby_no_valid_deck'),
                spacing: 12,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: theme.colorScheme.error,
                  ),
                  Expanded(
                    child: Text(
                      'No valid deck available. Build a legal 50-card deck to '
                      'queue or join rooms.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              )
            else
              Semantics(
                label: 'Select active deck',
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Battle deck',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      key: const ValueKey('corsair_lobby_deck_dropdown'),
                      value: effectiveDeckId,
                      isExpanded: true,
                      items: [
                        for (final deck in validDecks)
                          DropdownMenuItem<String>(
                            value: deck.id,
                            child: Text(
                              '${deck.name} (${deck.leaderId})',
                              overflow: .ellipsis,
                            ),
                          ),
                      ],
                      onChanged: state.busy || state.queueStatus.inQueue
                          ? null
                          : (deckId) {
                              if (deckId != null) {
                                context.read<LobbyCubit>().selectDeck(deckId);
                              }
                            },
                    ),
                  ),
                ),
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
    final theme = Theme.of(context);
    final queue = state.queueStatus;
    final activeMode = queue.inQueue
        ? (queue.mode ?? _selectedMode)
        : _selectedMode;

    return Card(
      key: const ValueKey('corsair_lobby_matchmaking_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            Text('Matchmaking', style: theme.textTheme.titleMedium),
            Semantics(
              label: 'Matchmaking queue mode',
              child: SegmentedButton<QueueMode>(
                key: const ValueKey('corsair_lobby_queue_mode'),
                segments: const [
                  ButtonSegment<QueueMode>(
                    value: .casual,
                    label: Text('Casual'),
                    icon: Icon(Icons.explore_outlined),
                  ),
                  ButtonSegment<QueueMode>(
                    value: .ranked,
                    label: Text('Ranked'),
                    icon: Icon(Icons.emoji_events_outlined),
                  ),
                ],
                selected: {activeMode},
                onSelectionChanged: queue.inQueue || state.busy
                    ? null
                    : (selection) =>
                          setState(() => _selectedMode = selection.first),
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
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                    Expanded(
                      child: Text(
                        'Searching for a ${_modeLabel(activeMode)} opponent...',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
              Semantics(
                label: 'Cancel matchmaking queue',
                child: OutlinedButton.icon(
                  key: const ValueKey('corsair_lobby_cancel_queue_button'),
                  onPressed: state.busy
                      ? null
                      : () =>
                            unawaited(context.read<LobbyCubit>().cancelQueue()),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancel Queue'),
                ),
              ),
            ] else
              Semantics(
                label: 'Enter matchmaking queue',
                child: FilledButton.icon(
                  key: const ValueKey('corsair_lobby_enqueue_button'),
                  onPressed: state.busy || !hasValidDeck
                      ? null
                      : () => unawaited(
                          context.read<LobbyCubit>().enqueue(_selectedMode),
                        ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text('Find ${_modeLabel(_selectedMode)} Match'),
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
    final theme = Theme.of(context);
    final hostedRoomId = context.read<LobbyCubit>().hostedRoomId;

    return Card(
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
                Text('Rooms', style: theme.textTheme.titleMedium),
                Semantics(
                  label: 'Create room',
                  child: FilledButton.icon(
                    key: const ValueKey('corsair_lobby_create_room_button'),
                    onPressed: state.busy || !hasValidDeck
                        ? null
                        : () => unawaited(_openCreateRoomDialog()),
                    icon: const Icon(Icons.add),
                    label: const Text('Create Room'),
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
                    child: TextField(
                      key: const ValueKey('corsair_lobby_code_field'),
                      controller: _codeController,
                      decoration: const InputDecoration(
                        labelText: 'Join by 6-char code',
                        hintText: 'HARBOR',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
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
                  child: FilledButton.tonal(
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
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final playersText = room.guestHandle == null
        ? 'Host: ${room.hostHandle}'
        : '${room.hostHandle} vs ${room.guestHandle}';

    return DecoratedBox(
      key: ValueKey('corsair_lobby_room_${room.id}'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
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
                  style: theme.textTheme.titleSmall,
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
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (room.status == .waiting && isHosted)
                      Semantics(
                        label: 'Leave room ${room.title}',
                        child: OutlinedButton(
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
                        child: FilledButton.tonal(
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
                        child: OutlinedButton.icon(
                          key: ValueKey(
                            'corsair_lobby_spectate_room_${room.id}',
                          ),
                          onPressed: () => widget.onOpenMatch(room.matchId!),
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('Spectate'),
                        ),
                      ),
                    if (room.status == .active && !room.allowSpectators)
                      Text(
                        'Spectators Off',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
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
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('corsair_lobby_replays_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Text('Recent Replays', style: theme.textTheme.titleMedium),
            if (state.replays.isEmpty)
              Padding(
                key: const ValueKey('corsair_lobby_replays_empty'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No completed matches yet.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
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
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  detailText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Semantics(
              label: 'Watch replay ${replay.p1Handle} vs ${replay.p2Handle}',
              child: OutlinedButton.icon(
                key: ValueKey('corsair_lobby_watch_replay_${replay.matchId}'),
                onPressed: busy
                    ? null
                    : () => unawaited(_watchReplay(replay.matchId)),
                icon: const Icon(Icons.replay),
                label: const Text('Watch Replay'),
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
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}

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
import 'deck_picker_dialog.dart';
import 'lobby_live_sections.dart';
import 'lobby_panel.dart';
import 'lobby_scenes.dart';
import 'online_players_panel.dart';
import 'play_card.dart';

/// Material 3 expanded-window breakpoint for two-column lobby layout.
const double _expandedBreakpoint = 840;

/// A shorter change of the button would only look like a flicker.
const _shortestTry = Duration(milliseconds: 600);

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
    this.onOpenTournaments,
    this.soloModes = const [],
    this.onOpenSignIn,
    this.onReconnect,
    this.access = .signedIn,
    this.art,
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

  /// Opens the tournaments of the server, for those who are signed in.
  final VoidCallback? onOpenTournaments;

  /// More to play alone, next to [onPlaySolo].
  final List<SoloMode> soloModes;

  /// Looks for the server again, for [LobbyAccess.offline]. Ends when it is
  /// known if the server answers.
  final Future<void> Function()? onReconnect;

  /// Opens the page to sign in, for [LobbyAccess.signedOut].
  final VoidCallback? onOpenSignIn;

  /// Whether the player can play online.
  final LobbyAccess access;

  /// Tells which [availableDecks] can be played, and names their Leaders.
  final CardCatalog catalog;

  /// Draws the pictures of the Leaders. Without it they are ships.
  final LobbyArtBuilder? art;

  @override
  State<CorsairLobbyScreen> createState() => _CorsairLobbyScreenState();
}

class _CorsairLobbyScreenState extends State<CorsairLobbyScreen> {
  final _codeController = TextEditingController();
  QueueMode _selectedMode = .casual;
  String? _lastOpenedMatchId;
  bool _isReconnecting = false;
  Timer? _reconnectTimer;
  Completer<void>? _reconnectShown;

  /// What the player can do online. The page stays as it is while it looks for
  /// the server again, or else all of it would move twice.
  LobbyAccess get _access =>
      _isReconnecting && widget.access == .checking ? .offline : widget.access;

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
    if (_reconnectTimer case Timer(isActive: true) && final timer) {
      timer.cancel();
      // An error of the last try must still come out.
      _reconnectShown?.complete();
    }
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

  /// Shows for a moment that it tries, also when the answer is there at once.
  Future<void> _reconnect(Future<void> Function() onReconnect) async {
    if (_isReconnecting) return;
    final shown = _reconnectShown = Completer<void>();
    _reconnectTimer = Timer(_shortestTry, shown.complete);
    setState(() => _isReconnecting = true);
    try {
      await onReconnect();
    } finally {
      await shown.future;
      if (mounted) setState(() => _isReconnecting = false);
    }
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
      allowCoach: draft.allowCoach,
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final BoxConstraints(:maxWidth, :maxHeight) = constraints;
        final edge = maxWidth >= _expandedBreakpoint ? 24.0 : 16.0;
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final isWide = maxWidth >= _expandedBreakpoint * textScale;
        // Fills the window if this is all, or else shows that more follows.
        final isAll = _access == .offline;
        final heroHeight = (maxHeight * (isAll ? 0.52 : 0.44)).clamp(
          300.0,
          620.0,
        );
        final tileHeight = (maxHeight * (isAll ? 0.29 : 0.2)).clamp(
          120.0,
          340.0,
        );
        final columns = ((maxWidth - edge * 2 + 16) / (256 * textScale + 16))
            .floor()
            .clamp(1, 6);

        final hero = _buildHero(
          context,
          state: ready,
          decks: decks,
          deck: deck,
          isNarrow: maxWidth < 600 * textScale,
          minHeight: heroHeight,
        );
        final onlinePanel = _buildOnlinePanel(
          context,
          state: ready,
          hasValidDeck: deck != null,
          hasPicture: isWide,
        );
        final tiles = _buildTiles(
          withDeck(widget.onPlayGoldfish),
          pictureHeight: columns == 1 ? null : tileHeight,
        );
        return SingleChildScrollView(
          key: const ValueKey('corsair_lobby_scroll'),
          padding: EdgeInsets.fromLTRB(edge, edge, edge, edge),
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
              if (isWide && onlinePanel != null)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: .stretch,
                    spacing: 16,
                    children: [
                      Expanded(flex: 13, child: hero),
                      Expanded(flex: 6, child: onlinePanel),
                    ],
                  ),
                )
              else ...[
                hero,
                ?onlinePanel,
              ],
              if (tiles.isNotEmpty) ModeTiles(columns: columns, tiles: tiles),
              if (_access != .offline) ...[
                _buildHeader(context, ready),
                if (ready case LobbyReady(onlinePlayers: final players)
                    when _access == .signedIn && players.isNotEmpty)
                  OnlinePlayersPanel(
                    key: const ValueKey('corsair_lobby_online_card'),
                    players: players,
                  ),
                online,
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildHero(
    BuildContext context, {
    required LobbyReady? state,
    required List<SavedDeckDto> decks,
    required SavedDeckDto? deck,
    required bool isNarrow,
    required double minHeight,
  }) {
    VoidCallback? withDeck(void Function(SavedDeckDto? deck)? play) =>
        play == null ? null : () => play(deck);
    final onPlaySolo = withDeck(widget.onPlaySolo);
    final onSoloSetup = withDeck(widget.onSoloSetup);
    final onContinueSolo = onPlaySolo == null ? null : widget.onContinueSolo;

    return PlayHero(
      deck: deck,
      leader: deck == null ? null : widget.catalog[deck.leaderId],
      words: widget.catalog.words,
      art: widget.art,
      isNarrow: isNarrow,
      minHeight: minHeight,
      notice: Row(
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
      ),
      actions: [
        if (onPlaySolo != null)
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              if (onContinueSolo != null)
                Semantics(
                  identifier: 'corsair_continue_solo_button',
                  child: RealmButton(
                    key: const ValueKey('corsair_continue_solo_button'),
                    onPressed: onContinueSolo,
                    icon: const Icon(RealmIcons.play),
                    child: const Text('Continue Match'),
                  ),
                ),
              Semantics(
                identifier: 'corsair_quick_solo_button',
                child: onContinueSolo == null
                    ? RealmButton(
                        key: const ValueKey('corsair_quick_solo_button'),
                        onPressed: onPlaySolo,
                        icon: const Icon(RealmIcons.play),
                        child: const Text('Quick Solo Bot'),
                      )
                    : RealmButton.soft(
                        key: const ValueKey('corsair_quick_solo_button'),
                        onPressed: onPlaySolo,
                        icon: const Icon(RealmIcons.robot),
                        child: const Text('New Solo Match'),
                      ),
              ),
              if (onSoloSetup != null)
                Semantics(
                  identifier: 'corsair_solo_setup_button',
                  child: RealmButton.outline(
                    key: const ValueKey('corsair_solo_setup_button'),
                    onPressed: onSoloSetup,
                    icon: const Icon(RealmIcons.sliders),
                    child: const Text('Solo Setup'),
                  ),
                ),
            ],
          ),
        if (onContinueSolo != null)
          Text(
            'A new match replaces the unfinished one.',
            style: context.texts.small,
          ),
      ],
      links: Wrap(
        children: [
          if (decks.length > 1)
            Semantics(
              identifier: 'corsair_lobby_change_deck_button',
              child: RealmButton.quiet(
                key: const ValueKey('corsair_lobby_change_deck_button'),
                onPressed: _canChangeDeck(state)
                    ? () => unawaited(_chooseDeck(decks, deck?.id))
                    : null,
                icon: const Icon(RealmIcons.arrowsLeftRight),
                child: const Text('Change Deck'),
              ),
            ),
          if (widget.onOpenDeckBuilder != null)
            Semantics(
              identifier: 'corsair_lobby_deck_builder_button',
              child: RealmButton.quiet(
                key: const ValueKey('corsair_lobby_deck_builder_button'),
                onPressed: widget.onOpenDeckBuilder,
                icon: const Icon(RealmIcons.cards),
                child: const Text('Deck Builder'),
              ),
            ),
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
        ],
      ),
    );
  }

  static bool _canChangeDeck(LobbyState? state) =>
      state is LobbyReady && !state.busy && !state.queueStatus.inQueue;

  Future<void> _chooseDeck(List<SavedDeckDto> decks, String? selected) async {
    final deck = await showDeckPickerDialog(
      context,
      decks: decks,
      catalog: widget.catalog,
      selectedId: selected,
      art: widget.art,
    );
    if (deck == null || !mounted) return;
    final cubit = context.read<LobbyCubit>();
    // A search may have started meanwhile, such as in another window.
    if (_canChangeDeck(cubit.state)) cubit.selectDeck(deck.id);
  }

  /// More to play alone. Nothing of it needs an account.
  List<Widget> _buildTiles(
    VoidCallback? onPlayGoldfish, {
    required double? pictureHeight,
  }) {
    if (widget.onPlaySolo == null) return const [];
    ModeTile tile(
      String name,
      LobbyScene scene,
      String label,
      String hint,
      VoidCallback onOpen,
    ) => ModeTile(
      key: ValueKey(name),
      name: name,
      scene: scene,
      label: label,
      hint: hint,
      onOpen: onOpen,
      pictureHeight: pictureHeight,
    );
    final onContinue = widget.onContinueGoldfish;
    return [
      for (final mode in widget.soloModes)
        tile(
          'corsair_mode_${mode.name}_button',
          mode.scene,
          mode.label,
          mode.hint,
          mode.onOpen,
        ),
      if (onContinue != null)
        tile(
          'corsair_continue_goldfish_button',
          .goldfish,
          'Continue Practice',
          'Go on where you left the table.',
          onContinue,
        ),
      if (onPlayGoldfish != null)
        tile(
          'corsair_quick_goldfish_button',
          .goldfish,
          onContinue == null ? 'Goldfish Practice' : 'New Practice',
          onContinue == null
              ? 'Try your deck alone, without an opponent.'
              : 'A new practice replaces the unfinished one.',
          onPlayGoldfish,
        ),
      if (widget.onReviewMatches case final onReview?)
        tile(
          'corsair_review_matches_button',
          .replay,
          'Review a Match',
          'Watch a match against the bot again, and see what was better.',
          onReview,
        ),
    ];
  }

  /// `null` while it is not known what the player can do online.
  Widget? _buildOnlinePanel(
    BuildContext context, {
    required LobbyReady? state,
    required bool hasValidDeck,
    required bool hasPicture,
  }) => switch (_access) {
    .checking => null,
    .signedOut => OnlinePanel(
      hasPicture: hasPicture,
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
    ),
    .offline => OnlinePanel(
      hasPicture: hasPicture,
      isOffline: true,
      hint:
          'The server cannot be reached. Solo play and your decks work '
          'without it.',
      children: [
        Semantics(
          identifier: 'corsair_lobby_reconnect_button',
          child: RealmButton.soft(
            key: const ValueKey('corsair_lobby_reconnect_button'),
            onPressed: switch (widget.onReconnect) {
              final onReconnect? when !_isReconnecting => () => unawaited(
                _reconnect(onReconnect),
              ),
              _ => null,
            },
            icon: _isReconnecting
                ? const RealmSpinner(size: 20)
                : const Icon(RealmIcons.refresh),
            child: Text(_isReconnecting ? 'Trying…' : 'Try again'),
          ),
        ),
      ],
    ),
    .signedIn when state == null => null,
    .signedIn => _buildMatchmakingPanel(
      context,
      state: state!,
      hasValidDeck: hasValidDeck,
      hasPicture: hasPicture,
    ),
  };

  /// Without an account, the sections that would only fail are not there.
  Widget _buildReady(BuildContext context, LobbyReady state) {
    final isSignedIn = _access == .signedIn;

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
      if (_access == .signedIn)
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
        decoration: RealmStyle.of(context)
            .plate(.control, color: colors.dangerSoft),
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

  Widget _buildMatchmakingPanel(
    BuildContext context, {
    required LobbyReady state,
    required bool hasValidDeck,
    required bool hasPicture,
  }) {
    final queue = state.queueStatus;
    final activeMode = queue.inQueue
        ? (queue.mode ?? _selectedMode)
        : _selectedMode;

    return OnlinePanel(
      key: const ValueKey('corsair_lobby_matchmaking_card'),
      hasPicture: hasPicture,
      hint: 'Matchmaking finds another player for you.',
      children: [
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
                const SizedBox(width: 20, height: 20, child: RealmSpinner()),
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
                  : () => unawaited(context.read<LobbyCubit>().cancelQueue()),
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
        if (widget.onOpenTournaments case final onOpen?)
          Semantics(
            identifier: 'corsair_lobby_tournaments_button',
            child: RealmButton.outline(
              key: const ValueKey('corsair_lobby_tournaments_button'),
              onPressed: onOpen,
              icon: const Icon(RealmIcons.trophy),
              child: const Text('Tournaments'),
            ),
          ),
      ],
    );
  }

  Widget _buildRoomsSection(
    BuildContext context, {
    required LobbyReady state,
    required bool hasValidDeck,
  }) {
    return LobbyPanel(
      key: const ValueKey('corsair_lobby_rooms_card'),
      scene: .harbor,
      title: 'Rooms',
      trailing: Semantics(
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
      children: [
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
                    FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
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
          for (final room in state.rooms)
            _buildRoomRow(
              context,
              room: room,
              busy: state.busy,
              hasValidDeck: hasValidDeck,
            ),
      ],
    );
  }

  Widget _buildRoomRow(
    BuildContext context, {
    required RoomSummaryDto room,
    required bool busy,
    required bool hasValidDeck,
  }) {
    final colors = context.colors;
    final playersText = room.guestHandle == null
        ? 'Host: ${room.hostHandle}'
        : '${room.hostHandle} vs ${room.guestHandle}';

    return LobbyRow(
      key: ValueKey('corsair_lobby_room_${room.id}'),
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
              Text(room.title, style: context.texts.name, overflow: .ellipsis),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (room.status != .waiting || !room.isHost)
                    _StatusChip(label: room.code),
                  _StatusChip(
                    label: room.visibility == .publicRoom
                        ? 'Public'
                        : 'Private',
                  ),
                  if (!room.allowCoach) const _StatusChip(label: 'No coach'),
                  _StatusChip(label: _roomStatusLabel(room.status)),
                ],
              ),
            ],
          ),
          if (room.status == .waiting && room.isHost)
            _RoomCode(code: room.code),
          Wrap(
            alignment: .spaceBetween,
            crossAxisAlignment: .center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: .min,
                spacing: 8,
                children: [
                  PlayerBadge(handle: room.hostHandle),
                  if (room.guestHandle case final guest?)
                    PlayerBadge(handle: guest),
                  Flexible(
                    child: Text(playersText, style: context.texts.small),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (room.status == .waiting && room.isHost)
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
                  if (room.status == .waiting && !room.isHost)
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
                        key: ValueKey('corsair_lobby_spectate_room_${room.id}'),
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
    );
  }

  Widget _buildReplaysSection(BuildContext context, LobbyReady state) {
    const key = ValueKey('corsair_lobby_replays_card');
    const title = 'Recent Replays';
    return state.replays.isEmpty
        ? EmptyLobbyPanel(
            key: key,
            scene: .replay,
            title: title,
            text: Text(
              'No completed matches yet.',
              key: const ValueKey('corsair_lobby_replays_empty'),
              style: context.texts.small,
            ),
          )
        : LobbyPanel(
            key: key,
            scene: .replay,
            title: title,
            children: [
              for (final replay in state.replays)
                _buildReplayRow(context, replay: replay, busy: state.busy),
            ],
          );
  }

  Widget _buildReplayRow(
    BuildContext context, {
    required ReplaySummaryDto replay,
    required bool busy,
  }) {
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

    return LobbyRow(
      key: ValueKey('corsair_lobby_replay_${replay.matchId}'),
      child: InfoWithAction(
        info: PlayersLine(
          p1: replay.p1Handle,
          p2: replay.p2Handle,
          details: Text(detailText, style: context.texts.small),
        ),
        action: Semantics(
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
    .roundTime => 'Ahead on Time',
    null => 'Ended early',
  };
}

/// The code of the player's own room, to give to a friend.
class const _RoomCode({required final String code}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: .center,
    spacing: 12,
    runSpacing: 4,
    children: [
      Text('Your friend joins with this code:', style: context.texts.small),
      Text(
        code,
        key: const ValueKey('corsair_lobby_own_room_code'),
        // Read letter by letter.
        semanticsLabel: code.split('').join(' '),
        style: context.texts.body.copyWith(
          fontSize: 26,
          fontWeight: .w700,
          letterSpacing: 3,
        ),
      ),
      Semantics(
        identifier: 'corsair_lobby_copy_code_button',
        child: RealmIconButton(
          key: const ValueKey('corsair_lobby_copy_code_button'),
          tooltip: 'Copy the code',
          onPressed: () => unawaited(_copy(context)),
          icon: const Icon(RealmIcons.copy),
        ),
      ),
    ],
  );

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (context.mounted) {
      RealmToasts.of(context).show('Code copied');
    }
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: RealmStyle.of(context).plate(.small, color: colors.leafSoft),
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

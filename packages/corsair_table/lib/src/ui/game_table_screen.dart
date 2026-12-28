import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import '../look/design_paint.dart';
import '../look/player_looks.dart';
import '../sound/sound_scope.dart';
import 'ability_labels.dart';
import 'action_log_sheet.dart';
import 'arrange_cards.dart';
import 'attack_arrow.dart';
import 'card_art.dart';
import 'card_buttons.dart';
import 'card_picker.dart';
import 'card_preview.dart';
import 'card_sort.dart';
import 'card_tile.dart';
import 'checkpoint_dialog.dart';
import 'energy_gauge.dart';
import 'match_end_dialog.dart';
import 'reactions.dart';
import 'report_problem_dialog.dart';
import 'table_dialogs.dart';
import 'table_effects.dart';
import 'table_treasures.dart';
import 'table_zones.dart';
import 'waiting_ring.dart';

part 'energy_giving.dart';
part 'table_bars.dart';

/// Dragging active Energy onto an own Leader or Character. How high up on the
/// card it is let go says how much of it the card gets.
final class const EnergyTokenDrag();

TableLegalHints _resolveHints(TableActive active, CardCatalog catalog) =>
    active.legalHints ??
    TableLegalHints.fromProjectedState(active.projectedState, catalog);

/// What the button that ends the phase of the viewer's turn says.
String _endLabel(TableActive active, CardCatalog catalog) {
  final turn = catalog.rules.turn;
  final phase = active.isViewerMainPhase
      ? active.projectedState.turnPhase(catalog.rules)
      : null;
  return phase == null || turn.isLastToAct(phase)
      ? 'End Turn'
      : 'End ${phase.name}';
}

/// What the viewer is asked at the moment, if they can answer.
PendingPrompt? _askedOf(TableActive active) =>
    switch (active.projectedState.pendingPrompt) {
      VisiblePrompt(:final prompt)
          when active.isInteractive &&
              prompt.player == active.projectedState.viewer.seat =>
        prompt,
      _ => null,
    };

/// The question that is answered by tapping cards on the table or in the hand.
SelectTargetsPrompt? _tapped(TableActive active) => switch (_askedOf(active)) {
  final SelectTargetsPrompt prompt
      when _areOnTable(active, prompt.candidateInstanceIds) =>
    prompt,
  _ => null,
};

/// Whether [candidates] can be tapped where they are: in play, or in the hand
/// of the viewer. Otherwise the player gets to see them on a [CardPicker].
bool _areOnTable(TableActive active, List<String> candidates) {
  final hand = active.bottomBoard.visibleHand ?? const <CardInstance>[];
  return candidates.every(
    (id) =>
        id == ReturnEnergyEffect.active ||
        id == ReturnEnergyEffect.rested ||
        active.projectedState.findInPlay(id) != null ||
        hand.any((card) => card.instanceId == id),
  );
}

/// Builds the review of the match that [replay] shows, in a column beside the
/// table, or with [isCompact] in a few lines above the buttons of the replay.
typedef ReplayReviewBuilder = Widget Function(
  BuildContext context,
  TableActive replay, {
  required bool isCompact,
});

/// Responsive interactive playmat for solo bot, goldfish, online, and replay
/// matches.
///
/// Expects a [TableCubit] above it in the widget tree.
class GameTableScreen extends StatelessWidget {
  /// Creates a [GameTableScreen].
  const GameTableScreen({
    this.onBack,
    this.nowMs,
    this.cardArtBuilder,
    this.storage,
    this.reviewBuilder,
    this.onOpenSettings,
    this.exitLabel = 'Return to Lobby',
    this.treasures = const {},
    super.key,
  });

  /// Opens the settings of the app from the menu of the table, if there are any.
  final ValueChanged<BuildContext>? onOpenSettings;

  /// What the button that calls [onBack] says at the end of a match.
  final String exitLabel;

  /// What each player has for the whole match, in a mode with treasures.
  final Map<PlayerSeat, List<Treasure>> treasures;

  /// Shows what there is to learn from the match while its replay is open.
  final ReplayReviewBuilder? reviewBuilder;

  /// Draws the artwork of a card, for an app that has some.
  final CardArtBuilder? cardArtBuilder;

  /// Keeps how the player sorts their cards, for the next match.
  final AppStorage? storage;

  /// Optional callback invoked when the user taps the Back button.
  final VoidCallback? onBack;

  /// Optional clock callback in epoch milliseconds for countdown chips.
  final int Function()? nowMs;

  @override
  Widget build(BuildContext context) => BlocBuilder<TableCubit, TableState>(
    builder: (context, state) => switch (state) {
      TableIdle() => _StatusPlaceholder(
        icon: RealmIcons.cards,
        title: 'No Active Match',
        message: 'Start a solo, goldfish, online, or replay session to play.',
        onBack: onBack,
        extraAction: Semantics(
          identifier: 'corsair_import_replay_button',
          child: RealmButton.outline(
            key: const ValueKey('corsair_import_replay_button'),
            onPressed: () => unawaited(
              _openImportReplayDialog(context, context.read<TableCubit>()),
            ),
            icon: const Icon(RealmIcons.fileArrowUp),
            child: const Text('Import Replay JSON'),
          ),
        ),
      ),
      TableConnecting(:final matchId) => _StatusPlaceholder(
        icon: RealmIcons.refresh,
        title: 'Connecting to Match',
        message: matchId == null
            ? 'Establishing match connection...'
            : 'Joining match $matchId...',
        loading: true,
        onBack: onBack,
      ),
      TableError(:final message) => _StatusPlaceholder(
        icon: RealmIcons.warningCircle,
        title: 'Unable to Load Match',
        message: message,
        onBack: onBack,
      ),
      final TableActive active => CardArtScope(
        builder: cardArtBuilder,
        child: _ActivePlaymat(
          active: active,
          catalog: context.read<TableCubit>().catalog,
          onBack: onBack,
          exitLabel: exitLabel,
          treasures: treasures,
          nowMs: nowMs,
          storage: storage,
          reviewBuilder: reviewBuilder,
          onOpenSettings: onOpenSettings,
        ),
      ),
    },
  );
}

class _StatusPlaceholder extends StatelessWidget {
  const _StatusPlaceholder({
    required this.icon,
    required this.title,
    required this.message,
    this.loading = false,
    this.onBack,
    this.extraAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool loading;
  final VoidCallback? onBack;
  final Widget? extraAction;

  @override
  Widget build(BuildContext context) {
    final showBack = onBack != null && !loading;
    final showExtra = extraAction != null && !loading;
    return RealmPage(
      topBar: onBack == null
          ? null
          : RealmTopBar(
              leading: RealmIconButton(
                key: const ValueKey('corsair_back'),
                tooltip: 'Back',
                icon: const Icon(RealmIcons.arrowLeft),
                onPressed: onBack,
              ),
              title: Text(title),
            ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: .min,
              spacing: 12,
              children: [
                if (loading)
                  const RealmSpinner(semanticsLabel: 'Connecting to match')
                else
                  Icon(icon, size: 48, color: context.colors.brand),
                Text(title, style: context.texts.heading, textAlign: .center),
                Text(
                  message,
                  style: context.texts.body.copyWith(
                    color: context.colors.inkSoft,
                  ),
                  textAlign: .center,
                ),
                if (showBack || showExtra)
                  Wrap(
                    alignment: .center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (showBack)
                        RealmButton.soft(
                          key: const ValueKey('corsair_placeholder_back'),
                          onPressed: onBack,
                          child: const Text('Back'),
                        ),
                      if (showExtra) extraAction!,
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivePlaymat extends StatefulWidget {
  const _ActivePlaymat({
    required this.active,
    required this.catalog,
    required this.exitLabel,
    required this.treasures,
    this.onBack,
    this.nowMs,
    this.storage,
    this.reviewBuilder,
    this.onOpenSettings,
  });

  final TableActive active;
  final ReplayReviewBuilder? reviewBuilder;
  final ValueChanged<BuildContext>? onOpenSettings;
  final CardCatalog catalog;
  final String exitLabel;
  final Map<PlayerSeat, List<Treasure>> treasures;
  final VoidCallback? onBack;
  final int Function()? nowMs;
  final AppStorage? storage;

  @override
  State<_ActivePlaymat> createState() => _ActivePlaymatState();
}

class _ActivePlaymatState extends State<_ActivePlaymat> {
  final List<String> _pendingMultiTargets = [];
  int? _lastPromptSequence;

  /// The card of the hand that waits until a Character has made room for it.
  String? _roomFor;

  /// The card for which the player is choosing how much Energy it gets.
  String? _givingTo;
  bool _actionLogOpen = false;

  /// Whether the log is beside the table, where there is room for that.
  bool _actionLogDocked = false;

  /// How the player looks at their hand, and at a trash. It stays on until they
  /// choose something else.
  late CardSort _handSort = .recall(widget.storage, 'hand');
  late CardSort _trashSort = .recall(widget.storage, 'trash');

  /// The card that the player drags.
  final _drag = TableDrag();

  @override
  void initState() {
    super.initState();
    _drag.addListener(() => setState(() {}));
    _lastPromptSequence = widget.active.projectedState.sequence;
  }

  @override
  void didUpdateWidget(covariant _ActivePlaymat oldWidget) {
    super.didUpdateWidget(oldWidget);
    final seq = widget.active.projectedState.sequence;
    if (_lastPromptSequence != seq) {
      _lastPromptSequence = seq;
      _pendingMultiTargets.clear();
      _roomFor = null;
    }
    // The log of the match would hide the review that was asked for.
    if (widget.active.mode == .replay &&
        oldWidget.active.mode != .replay &&
        widget.reviewBuilder != null) {
      _actionLogDocked = false;
    }
    // Whoever chooses something else no longer makes room.
    final TableActive(
      :selectedHandInstanceId,
      :selectedAttackerInstanceId,
      :attachingEnergy,
    ) = widget.active;
    if (attachingEnergy ||
        selectedHandInstanceId != null ||
        selectedAttackerInstanceId != null) {
      _roomFor = null;
    }
    if (!attachingEnergy) {
      _givingTo = null;
    } else if (!oldWidget.active.attachingEnergy) {
      // Whoever has chosen a card already means that one.
      final chosen = oldWidget.active.selectedAttackerInstanceId;
      _givingTo = chosen != null && _canGive(chosen) ? chosen : null;
    }
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  /// Ends what the player has begun with another card.
  void _startDrag() {
    _roomFor = null;
    context.read<TableCubit>().clearSelection();
  }

  /// The player lets go of the card [id] of the hand.
  void _dropHandCard(String id) {
    if (_drag.isOverTable && _play(id)) {
      _drag.drop();
    } else {
      _drag.goBack();
    }
  }

  /// The player lets go of the arrow from the card [id].
  void _dropAttack(String id) {
    final target = _drag.aimedAt;
    if (target == null) return _drag.goBack();
    _drag.drop();
    unawaited(
      context.read<TableCubit>().submitAction(
        DeclareAttackAction(attackerInstanceId: id, targetInstanceId: target),
      ),
    );
  }

  /// Whether there is something to choose for the card [id].
  bool _canGive(String id) =>
      widget.active.bottomBoard.activeEnergy > 1 &&
      _resolveHints(widget.active, widget.catalog).energyTargetIds.contains(id);

  /// Plays [card] of the hand. On a full board, the player first taps the
  /// Character that makes room. Where the rules allow no more, the engine says
  /// why it cannot be played. Returns whether the match has been asked.
  bool _play(String card) {
    final active = widget.active;
    final GameRules(:fullBoard, :maxCharacters) = widget.catalog.rules;
    final definition = active.bottomBoard.visibleHand
        ?.where((c) => c.instanceId == card)
        .map((c) => widget.catalog.require(c.cardId))
        .firstOrNull;
    final needsRoom =
        definition?.type == .character &&
        active.allows(.play, widget.catalog) &&
        (active.legalHints == null ||
            active.legalHints!.playableHandIds.contains(card)) &&
        fullBoard != .refuse &&
        active.bottomBoard.characters.length >= maxCharacters;
    if (needsRoom) {
      // Its preview would be over the Characters that are to be tapped.
      context.read<TableCubit>().clearSelection();
      setState(() => _roomFor = card);
      return false;
    }
    unawaited(
      context.read<TableCubit>().submitAction(
        active.isViewerDefending
            ? PlayCounterCardAction(handInstanceId: card)
            : PlayCardAction(handInstanceId: card),
      ),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        // Whoever still holds it from something else does not mean the turn.
        const SingleActivator(LogicalKeyboardKey.space, includeRepeats: false):
            _onSpaceShortcut,
        const SingleActivator(LogicalKeyboardKey.keyE): _onEnergyShortcut,
        const SingleActivator(LogicalKeyboardKey.keyL): _onActionLogShortcut,
        const SingleActivator(LogicalKeyboardKey.keyM): _onMarkShortcut,
        const SingleActivator(LogicalKeyboardKey.escape): _onEscapeShortcut,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _onReplayStepShortcut(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _onReplayStepShortcut(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
            _onReplayTurnShortcut(isBack: true),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
            _onReplayTurnShortcut(isBack: false),
        const SingleActivator(LogicalKeyboardKey.keyP):
            _onReplayPlayPauseShortcut,
      },
      child: Focus(
        autofocus: true,
        child: TableSounds(
          active: widget.active,
          child: TableEffects(
            active: widget.active,
            catalog: widget.catalog,
            drag: _drag,
            onDraw: () => SoundScope.play(context, .draw),
            child: MatchEndNotice(
              active: widget.active,
              exitLabel: widget.exitLabel,
              onExit: widget.onBack,
              child: _buildScaffold(context),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether the page is so wide that what is no card goes beside the table.
  static bool _hasRail(Size page) =>
      page.width >= 640 && page.width > page.height * 1.15;

  /// Whether that column is high enough to show a card, or the log.
  static bool _hasRoomyRail(Size page) => _hasRail(page) && page.height >= 600;

  /// Whether there is room for a column between the table and the other one.
  static bool _canDockLog(Size page) =>
      _hasRail(page) && page.width >= 1180 && page.height >= 560;

  static const _dockedLogWidth = 320.0;

  /// A match that two bots still play has nothing to review yet.
  Widget? _review({required bool isCompact}) =>
      widget.active.mode == .replay &&
          widget.active.replayRecord != null &&
          !widget.active.replayGoesOn
      ? widget.reviewBuilder?.call(context, widget.active, isCompact: isCompact)
      : null;

  Widget _buildScaffold(BuildContext context) => RealmPage(
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, page) => Stack(
          children: [
            Positioned.fill(child: _page(page.biggest)),
            if (_givingTo case final id?)
              Positioned.fill(
                child: AboveTableEffects(
                  child: _energyGauge(id) ?? const SizedBox.shrink(),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  /// Beside the card [id]: how much Energy it gets.
  Widget? _energyGauge(String id) {
    final active = widget.active;
    final found = active.projectedState.findInPlay(id);
    if (found == null || !_canGive(id)) return null;
    return EnergyGauge(
      key: ValueKey('corsair_energy_gauge_$id'),
      place: .card(id),
      steps: _energySteps(active, widget.catalog, found.$2),
      card: widget.catalog.require(found.$2.cardId),
      words: widget.catalog.words,
      onGive: (amount) => unawaited(
        context.read<TableCubit>().submitAction(
          AttachEnergyAction(targetInstanceId: id, amount: amount),
        ),
      ),
    );
  }

  Widget _page(Size page) {
    final active = widget.active;
    final catalog = widget.catalog;
    final hasRail = _hasRail(page);
    final isRoomy = _hasRoomyRail(page);
    final canDock = _canDockLog(page);
    final docksLog = _actionLogDocked && canDock;
    // There is only room for one of the two, and the log can be closed.
    final review = canDock && !docksLog ? _review(isCompact: false) : null;
    final textScale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final panel = _panel(isRoomy: isRoomy, isTall: page.height >= 760);
    final onOpenTreasures = widget.treasures.values.every((own) => own.isEmpty)
        ? null
        : () => unawaited(
            showTreasuresDialog(context, [
              for (final seat in [active.topSeat, active.bottomSeat])
                (
                  handle: active.handleOf(seat),
                  treasures: widget.treasures[seat] ?? const [],
                ),
            ]),
          );
    final icons = _TableIcons(
      active: active,
      catalog: catalog,
      onToggleActionLog: () => unawaited(_toggleActionLog()),
      handSort: _handSort,
      onSortHand: hasRail ? null : _sortHand,
      onOpenSettings: widget.onOpenSettings,
      // Where there is room beside the table, they are in sight.
      onOpenTreasures: isRoomy ? null : onOpenTreasures,
      hasShortcuts: hasRail,
      hasMarkButton: hasRail && _SideRail.hasRoomToMark(page.width),
    );
    // The bars are always as high, so the cards stay as large.
    final room = hasRail
        ? Size(
            page.width -
                _SideRail.widthFor(page.width) -
                (docksLog || review != null ? _dockedLogWidth : 0),
            page.height,
          )
        : Size(
            page.width,
            page.height - _TopBar.height - _BottomBar.heightFor(textScale),
          );
    final metrics = TableMetrics.fit(
      room,
      textScale: textScale,
      isPhone: !hasRail,
      places: TableMetrics.placesFor(allowed: catalog.rules.maxCharacters),
    );
    // Small cards have no room for buttons, and without the column beside the
    // table, nothing would say what the card does.
    final cardButtons = isRoomy
        ? CardButtonsRoom.on(metrics.cardWidth, textScale: textScale)
        : null;
    final answersOn = cardButtons == null
        ? null
        : _answersOn(active, cardButtons);
    final status = _statusOf(
      context,
      active: active,
      catalog: catalog,
      chosen: _pendingMultiTargets,
      onConfirm: _confirmMultiTargets,
      onCancelRoom: _roomFor == null
          ? null
          : () => setState(() => _roomFor = null),
      isGiving: _givingTo != null,
      isOnPanel: panel != null,
      isOnCard: answersOn != null,
      isPhone: !hasRail,
    );
    final table = _buildTable(
      metrics: metrics,
      hasCardButtons: cardButtons != null,
      answersOn: answersOn,
      isCompact: !hasRail,
      hasTray: !isRoomy,
      review: canDock ? null : _review(isCompact: true),
    );
    if (hasRail) {
      return CardPreviewHost(
        isEnabled: !active.attachingEnergy,
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: table),
                  if (panel != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height:
                          (isRoomy ? _panelHeight(room, textScale) : null) ??
                          room.height,
                      child: AboveTableEffects(child: panel),
                    ),
                ],
              ),
            ),
            if (review != null) SizedBox(width: _dockedLogWidth, child: review),
            if (docksLog)
              SizedBox(
                width: _dockedLogWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: context.colors.surface),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ActionLogSheet(
                      entries: active.projectedState.log,
                      p1Handle: active.p1Handle,
                      p2Handle: active.p2Handle,
                      viewerSeat: active.projectedState.viewer.seat,
                      words: catalog.words,
                      onClose: () => setState(() => _actionLogDocked = false),
                    ),
                  ),
                ),
              ),
            SizedBox(
              width: _SideRail.widthFor(page.width),
              child: _SideRail(
                active: active,
                catalog: catalog,
                status: status,
                icons: icons,
                handSort: _handSort,
                onSortHand: _sortHand,
                onPlay: _play,
                isRoomy: isRoomy,
                hasCardButtons: cardButtons != null,
                isTall: page.height >= 760,
                treasures: widget.treasures,
                treasureRows: TreasureList.rowsFor(
                  page.height,
                  textScale: textScale,
                ),
                onOpenTreasures: isRoomy ? onOpenTreasures : null,
                onBack: widget.onBack,
                nowMs: widget.nowMs,
              ),
            ),
          ],
        ),
      );
    }
    return CardPreviewHost(
      isEnabled: !active.attachingEnergy,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          _TopBar(
            active: active,
            catalog: catalog,
            icons: icons,
            onBack: widget.onBack,
            nowMs: widget.nowMs,
          ),
          if (active.reconnecting) const _ReconnectingBanner(),
          if (active.errorBanner case final banner?)
            _ErrorBanner(
              message: banner,
              maxHeight: MediaQuery.sizeOf(context).height / 4,
              onDismiss: context.read<TableCubit>().clearErrorBanner,
            ),
          Expanded(
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    Expanded(child: table),
                    _BottomBar(
                      active: active,
                      catalog: catalog,
                      status: status,
                    ),
                  ],
                ),
                if (panel != null)
                  Positioned.fill(child: AboveTableEffects(child: panel)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _sortHand(CardSort sort) {
    setState(() => _handSort = sort);
    sort.keep(widget.storage, 'hand');
  }

  /// Both boards and the hand, and nothing else.
  Widget _buildTable({
    required TableMetrics metrics,
    required bool hasCardButtons,
    required String? answersOn,
    required bool isCompact,
    required bool hasTray,
    required Widget? review,
  }) {
    final active = widget.active;
    final catalog = widget.catalog;
    _BoardZoneSection board({required bool isBottom}) => _BoardZoneSection(
      active: active,
      board: isBottom ? active.bottomBoard : active.topBoard,
      handle: isBottom ? active.bottomHandle : active.topHandle,
      catalog: catalog,
      compact: isCompact,
      metrics: metrics,
      hasCardButtons: hasCardButtons,
      answersOn: answersOn,
      isBottom: isBottom,
      pendingMultiTargets: _pendingMultiTargets,
      isMakingRoom: _roomFor != null,
      givingTo: _givingTo,
      drag: _drag,
      onDragStart: _startDrag,
      onDropAttack: _dropAttack,
      onBoardTap: _handleBoardCardTap,
      trashSort: _trashSort,
      // The next time a trash is opened, it is sorted like that.
      onSortTrash: (sort) {
        setState(() => _trashSort = sort);
        sort.keep(widget.storage, 'trash');
      },
    );
    final hand = active.mode == .replay
        // On a phone on its side, half of the room is for the table.
        ? ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height / 2,
            ),
            child: SingleChildScrollView(
              child: _ReplayDock(
                active: active,
                catalog: catalog,
                compact: isCompact,
                review: review,
              ),
            ),
          )
        : active.bottomBoard.visibleHand == null
        ? null
        : Padding(
            padding: const EdgeInsets.all(4),
            child: _HandCards(
              active: active,
              catalog: catalog,
              metrics: metrics,
              sort: _handSort,
              chosen: _pendingMultiTargets,
              waiting: _roomFor,
              drag: _drag,
              onDragStart: _startDrag,
              onDrop: _dropHandCard,
              onPlay: _play,
              onPick: _handleBoardCardTap,
            ),
          );
    final table = Column(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          key: const ValueKey('corsair_drop_zone'),
          child: EffectAnchor(
            place: const .boards(),
            child: LayoutBuilder(
              builder: (context, box) {
                final height = math.max(box.maxHeight / 2, metrics.boardHeight);
                final look = LookScope.of(context);
                return SingleChildScrollView(
                  child: OnMat(
                    design: look.isOneMat ? look.mine.mat : null,
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        for (final isBottom in const [false, true])
                          SizedBox(
                            height: height,
                            child: board(isBottom: isBottom),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        ?hand,
      ],
    );
    // The cards take their own taps, so these are the ones between them. No card
    // does anything on a right-click, so that works on top of them, too.
    final page = GestureDetector(
      key: const ValueKey('corsair_table_ground'),
      behavior: .opaque,
      excludeFromSemantics: true,
      onTap: _letGo,
      onSecondaryTap: _letGo,
      child: table,
    );
    if (!hasTray) return page;
    final hasHandCard = active.selectedHandInstanceId != null;
    return Stack(
      children: [
        Positioned.fill(child: page),
        // A card of the hand has no target on the board, so its text is over
        // the board below. The buttons for a card on the board are over the
        // hand, away from all targets.
        Positioned(
          left: 6,
          right: 6,
          bottom: 6 + (hasHandCard ? metrics.handCardHeight + 12 : 0),
          child: Align(
            alignment: .bottomRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: _SelectionTray(
                active: active,
                catalog: catalog,
                onPlay: _play,
              ),
            ),
          ),
        ),
      ],
    );
  }

  bool _isTextInputFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _onSpaceShortcut() {
    if (_isTextInputFocused()) return;
    final active = widget.active;
    final cubit = context.read<TableCubit>();
    if (active.isViewerMainPhase) {
      unawaited(cubit.endTurn());
    } else if (active.isViewerDefending &&
        active.projectedState.battle?.step == .counter) {
      unawaited(cubit.submitAction(const PassCounterStepAction()));
    }
  }

  void _onEnergyShortcut() {
    if (_isTextInputFocused()) return;
    context.read<TableCubit>().toggleAttachEnergyMode();
  }

  void _onActionLogShortcut() {
    if (_isTextInputFocused()) return;
    unawaited(_toggleActionLog());
  }

  void _onMarkShortcut() {
    if (_isTextInputFocused()) return;
    markMoment(context, context.read<TableCubit>());
  }

  void _onEscapeShortcut() {
    if (_isTextInputFocused()) return;
    _letGo();
  }

  /// Ends whatever the player has begun with a card, without doing it.
  void _letGo() {
    if (_drag.isHeld) return _drag.goBack();
    if (_roomFor != null) setState(() => _roomFor = null);
    context.read<TableCubit>().clearSelection();
  }

  void _onReplayStepShortcut(int delta) {
    if (_isTextInputFocused() || widget.active.mode != .replay) return;
    context.read<TableCubit>().stepReplay(delta);
  }

  void _onReplayTurnShortcut({required bool isBack}) {
    if (_isTextInputFocused() || widget.active.mode != .replay) return;
    context.read<TableCubit>().stepReplayTurn(isBack: isBack);
  }

  void _onReplayPlayPauseShortcut() {
    if (_isTextInputFocused() || widget.active.mode != .replay) return;
    context.read<TableCubit>().toggleReplayAutoPlay();
  }

  Future<void> _toggleActionLog() async {
    if (context.size case final size? when _canDockLog(size)) {
      setState(() => _actionLogDocked = !_actionLogDocked);
      return;
    }
    if (_actionLogOpen) return;
    _actionLogOpen = true;
    try {
      final active = widget.active;
      await showActionLogSheet(
        context,
        entries: active.projectedState.log,
        p1Handle: active.p1Handle,
        p2Handle: active.p2Handle,
        viewerSeat: active.projectedState.viewer.seat,
        words: widget.catalog.words,
        updates: context
            .read<TableCubit>()
            .stream
            .where((state) => state is TableActive)
            .map((state) => (state as TableActive).projectedState.log),
      );
    } finally {
      _actionLogOpen = false;
    }
  }

  /// Whether the effect that asks can take all of [ids].
  bool _fitTogether(List<String> ids) => switch (_askedOf(widget.active)) {
    SelectTargetsPrompt(pendingEffect: TargetedEffect(:final target)) =>
      widget.active.projectedState.fitTogether(target, ids, widget.catalog),
    _ => true,
  };

  /// The cards that the match asks about and that are not on the table. Where
  /// nothing beside the table can show it, also the card that asks.
  Widget? _panel({required bool isRoomy, required bool isTall}) {
    final active = widget.active;
    final catalog = widget.catalog;
    final words = catalog.words;
    final prompt = _askedOf(active);
    void submit(GameAction action) =>
        unawaited(context.read<TableCubit>().submitAction(action));
    final key = ValueKey('corsair_ask_${active.projectedState.sequence}');
    return switch (prompt) {
      SelectTargetsPrompt(
        :final candidateInstanceIds,
        :final minTargets,
        :final maxTargets,
        :final pendingEffect,
      )
          when !_areOnTable(active, candidateInstanceIds) =>
        CardPicker(
          key: key,
          title: targetTitle(prompt, words: words),
          catalog: catalog,
          cards: {
            for (final id in candidateInstanceIds)
              id: _cardIn(active.projectedState, id),
          },
          isMine: (id) => _isOf(active.bottomSeat, id),
          eligible: candidateInstanceIds.toSet(),
          min: minTargets,
          max: maxTargets,
          fits: _fitTogether,
          note: switch (togetherLabel(pendingEffect).trim()) {
            '' => null,
            final label => label,
          },
          onConfirm: (ids) =>
              submit(SelectTargetsAction(targetInstanceIds: ids)),
          skip: minTargets > 0 ? null : const _SkipTargetsButton(),
        ),
      SelectFromRevealedPrompt(
        :final revealedCards,
        :final eligibleInstanceIds,
        :final picksLeft,
        :final search,
      ) =>
        CardPicker(
          key: key,
          title: switch (search?.to) {
            .trash => 'Take a card to the ${words.trash}',
            .lifeTop => 'Take a card to your ${words.life}',
            _ => 'Take a card',
          },
          catalog: catalog,
          cards: {for (final card in revealedCards) card.instanceId: card},
          eligible: eligibleInstanceIds.toSet(),
          min: 1,
          max: 1,
          note: picksLeft > 1 ? 'Up to $picksLeft more' : null,
          confirmLabel: 'Take',
          onConfirm: (ids) =>
              submit(SelectRevealedCardAction(chosenInstanceId: ids.single)),
          skip: Semantics(
            identifier: 'corsair_take_none',
            child: RealmButton.outline(
              key: const ValueKey('corsair_take_none'),
              onPressed: () => submit(const SelectRevealedCardAction()),
              child: const Text('Take None'),
            ),
          ),
        ),
      final ArrangeCardsPrompt prompt => ArrangeCards(
        key: key,
        prompt: prompt,
        catalog: catalog,
        onDone: submit,
      ),
      LifeTriggerPrompt(:final lifeCard) when !isRoomy || !isTall => _question(
        prompt,
        key: key,
        card: catalog.require(lifeCard.cardId),
        isTrigger: true,
      ),
      ConfirmAbilityPrompt(:final trigger) when !isRoomy => _question(
        prompt,
        key: key,
        card: catalog.require(trigger.sourceCardId),
      ),
      ChooseOptionPrompt(:final sourceInstanceId, :final abilityId)
          when !isRoomy =>
        switch (_cardIn(active.projectedState, sourceInstanceId)) {
          final card? => _question(
            prompt,
            key: key,
            card: catalog.require(card.cardId),
            isTrigger: catalog
                .require(card.cardId)
                .abilities
                .any((a) => a.id == abilityId && a.trigger == .lifeTrigger),
          ),
          null => null,
        },
      _ => null,
    };
  }

  /// How high the panel with the cards has to be, so that the table stays in
  /// sight above a few of them. `null` if they need all of the [room].
  double? _panelHeight(Size room, double textScale) {
    final (count, piles) = switch (_askedOf(widget.active)) {
      SelectTargetsPrompt(:final candidateInstanceIds) => (
        candidateInstanceIds.length,
        1,
      ),
      SelectFromRevealedPrompt(:final revealedCards) => (
        revealedCards.length,
        1,
      ),
      // Each pile has a place at its end.
      ArrangeCardsPrompt(:final cards, :final toBottom) =>
        toBottom ? (cards.length + 1, 2) : (cards.length, 1),
      _ => (0, 0),
    };
    if (count == 0) return null;
    final width = (room.height * 0.21).clamp(120, 320);
    final columns = math.max(1, (room.width - 16) ~/ (width + 8));
    final rows = (count / columns).ceil() * piles;
    // The title, the text of a card, and the buttons.
    final height =
        rows * (width * BoardCardTile.ratio + 12) + 84 + 100 * textScale;
    return height > room.height * 0.65 ? null : height;
  }

  Widget _question(
    PendingPrompt prompt, {
    required Key key,
    required CardDefinition card,
    bool isTrigger = false,
  }) {
    final (title, buttons) = _questionOf(
      context,
      widget.active,
      widget.catalog,
      prompt,
    );
    return _CardQuestionPanel(
      key: key,
      title: title,
      card: card,
      words: widget.catalog.words,
      text: isTrigger ? card.triggerText : card.effectText,
      note: prompt is LifeTriggerPrompt ? card.nameWithId : null,
      actions: buttons,
    );
  }

  void _toggleMultiTarget(String instanceId, int maxTargets) {
    setState(() {
      if (_pendingMultiTargets.contains(instanceId)) {
        _pendingMultiTargets.remove(instanceId);
      } else if (_pendingMultiTargets.length < maxTargets &&
          _fitTogether([..._pendingMultiTargets, instanceId])) {
        _pendingMultiTargets.add(instanceId);
      }
    });
  }

  void _confirmMultiTargets() {
    final chosen = List<String>.of(_pendingMultiTargets);
    setState(_pendingMultiTargets.clear);
    unawaited(
      context.read<TableCubit>().submitAction(
        SelectTargetsAction(targetInstanceIds: chosen),
      ),
    );
  }

  void _handleBoardCardTap(String instanceId) {
    final active = widget.active;
    final cubit = context.read<TableCubit>();
    if (_roomFor case final card?) {
      if (!active.bottomBoard.characters.any(
        (c) => c.instanceId == instanceId,
      )) {
        return;
      }
      setState(() => _roomFor = null);
      unawaited(
        cubit.submitAction(
          PlayCardAction(
            handInstanceId: card,
            trashCharacterInstanceId: instanceId,
          ),
        ),
      );
      return;
    }
    // Where a picker has all candidates, only it keeps what is chosen.
    final asked = _askedOf(active);
    if (asked is SelectTargetsPrompt && _tapped(active) == null) return;
    if (asked
        case SelectTargetsPrompt(:final candidateInstanceIds, :final maxTargets)
        when maxTargets > 1) {
      if (candidateInstanceIds.contains(instanceId)) {
        _toggleMultiTarget(instanceId, maxTargets);
      }
      return;
    }
    if (active.attachingEnergy) {
      final hints = _resolveHints(active, widget.catalog);
      if (!hints.energyTargetIds.contains(instanceId)) return;
      if (_canGive(instanceId)) {
        setState(() => _givingTo = instanceId == _givingTo ? null : instanceId);
        return;
      }
    }
    unawaited(cubit.tapBoardTarget(instanceId));
  }
}

/// Counts down to [deadlineMs], and builds itself again each second.
class _Countdown extends StatefulWidget {
  const _Countdown({
    required this.deadlineMs,
    required this.builder,
    this.nowMs,
  });

  final int deadlineMs;
  final int Function()? nowMs;
  final Widget Function(BuildContext context, int seconds) builder;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;
  late int _remaining;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Countdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deadlineMs != widget.deadlineMs ||
        oldWidget.nowMs != widget.nowMs) {
      _sync();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sync() {
    _timer?.cancel();
    _remaining = _compute();
    if (_remaining <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = _compute();
      if (next != _remaining && mounted) setState(() => _remaining = next);
      if (next <= 0) {
        _timer?.cancel();
        _timer = null;
      }
    });
  }

  int _compute() {
    final now = widget.nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;
    final diffMs = widget.deadlineMs - now;
    return diffMs <= 0 ? 0 : (diffMs / 1000).ceil().clamp(0, 9999);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _remaining);
}

class _HeaderBadge extends StatelessWidget {
  const _HeaderBadge({
    required this.label,
    required this.background,
    required this.foreground,
    super.key,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        label,
        style: context.texts.small.copyWith(
          color: foreground,
          fontWeight: .w600,
        ),
      ),
    ),
  );
}

class _ReconnectingBanner extends StatelessWidget {
  const _ReconnectingBanner();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = colors.onLeafSoft;
    return ColoredBox(
      key: const ValueKey('corsair_reconnecting_banner'),
      color: colors.leafSoft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          spacing: 8,
          children: [
            SizedBox.square(dimension: 14, child: RealmSpinner(color: fg)),
            Flexible(
              child: Text(
                'Reconnecting…',
                style: context.texts.small.copyWith(
                  color: fg,
                  fontWeight: .w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.onDismiss,
    this.maxLines,
    this.maxHeight = double.infinity,
  });

  final String message;

  /// Cuts a long message off where the other controls need the room.
  final int? maxLines;

  /// How high the message gets before it scrolls.
  final double maxHeight;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ColoredBox(
      key: const ValueKey('corsair_error_banner'),
      color: colors.dangerSoft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Icon(RealmIcons.warning, color: colors.onDangerSoft),
            const SizedBox(width: 8),
            Expanded(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: SingleChildScrollView(
                  child: Text(
                    message,
                    maxLines: maxLines,
                    overflow: maxLines == null ? null : .ellipsis,
                    style: context.texts.small.copyWith(
                      color: colors.onDangerSoft,
                    ),
                  ),
                ),
              ),
            ),
            RealmIconButton(
              key: const ValueKey('corsair_dismiss_error'),
              tooltip: 'Dismiss error',
              icon: Icon(RealmIcons.close, color: colors.onDangerSoft),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

class _BoardZoneSection extends StatelessWidget {
  const _BoardZoneSection({
    required this.active,
    required this.board,
    required this.handle,
    required this.catalog,
    required this.compact,
    required this.metrics,
    required this.hasCardButtons,
    required this.answersOn,
    required this.isBottom,
    required this.pendingMultiTargets,
    required this.isMakingRoom,
    required this.givingTo,
    required this.drag,
    required this.onDragStart,
    required this.onDropAttack,
    required this.onBoardTap,
    required this.trashSort,
    required this.onSortTrash,
  });

  final TableActive active;
  final ProjectedPlayerBoard board;
  final String handle;
  final CardCatalog catalog;
  final bool compact;
  final TableMetrics metrics;

  /// Whether what a card can do is on the card itself.
  final bool hasCardButtons;

  /// The card with the buttons that answer the question of the match. It can be
  /// one of the opponent.
  final String? answersOn;
  final bool isBottom;
  final List<String> pendingMultiTargets;

  /// Whether one of the player's Characters has to make room for another one.
  final bool isMakingRoom;

  /// The card for which the player is choosing how much Energy it gets.
  final String? givingTo;

  /// The card that the player drags.
  final TableDrag drag;
  final VoidCallback onDragStart;

  /// The player lets go of the arrow from a card.
  final ValueChanged<String> onDropAttack;
  final ValueChanged<String> onBoardTap;

  /// How the player looks at the cards of a trash.
  final CardSort trashSort;
  final ValueChanged<CardSort> onSortTrash;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final projected = active.projectedState;
    final words = catalog.words;
    final isActiveSeat = projected.activePlayer == board.seat;

    final look = LookScope.of(context);
    // What the cards of this side lie on.
    final mat = look.isOneMat ? look.mine.mat : look.side(isMine: isBottom).mat;

    final TableMetrics(:stacked, :gap, :sideWidth, :cardHeight) = metrics;
    final seat = board.seat;
    final life = EffectAnchor(
      place: .life(seat),
      child: _LifeColumn(
        life: board.life,
        catalog: catalog,
        isMine: isBottom,
        width: sideWidth,
        height: cardHeight,
        onInspectFaceUp: (def) => unawaited(
          showCardInspectorDialog(context, definition: def, words: words),
        ),
      ),
    );
    final pileHeight = stacked ? cardHeight : (cardHeight - gap) / 2;
    final topOfTrash = catalog[board.trash.lastOrNull?.cardId ?? ''];
    final trash = CardPile(
      key: ValueKey('corsair_trash_${board.seat.name}'),
      label: words.trash,
      count: board.trash.length,
      width: sideWidth,
      height: pileHeight,
      top: topOfTrash,
      onPressed: () => unawaited(
        showTrashViewerDialog(
          context,
          title: '$handle ${words.trash}',
          cards: board.trash,
          catalog: catalog,
          artBuilder: CardArtScope.maybeOf(context),
          sort: trashSort,
          onSort: onSortTrash,
        ),
      ),
    );
    final piles = [
      EffectAnchor(
        place: .deck(seat),
        child: CardPile(
          label: 'Deck',
          isMine: isBottom,
          count: board.deckCount,
          width: sideWidth,
          height: pileHeight,
        ),
      ),
      EffectAnchor(
        place: .trash(seat),
        child: topOfTrash == null
            ? trash
            : PreviewOnHover(
                card: PreviewedCard(definition: topOfTrash, words: words),
                child: trash,
              ),
      ),
    ];
    // Where the card of the hand that is dragged comes to lie.
    final played = isBottom ? _dragged?.type : null;
    final landing = switch (played) {
      .stage => 'stage',
      .character when board.characters.length < catalog.rules.maxCharacters =>
        'char_${board.characters.length}',
      _ => null,
    };
    Widget place(
      CardInstance? card,
      String name,
      String label,
      IconData icon,
    ) => _LandingMark(
      name: '${seat.name}_$name',
      isShown: name == landing,
      isOver: drag.isOverTable,
      child: _ZoneSlotSwitcher(
        child: card == null
            ? EmptySlot(
                key: ValueKey('zone_empty_$name'),
                label: label,
                icon: icon,
                metrics: metrics,
                isOnDesign: mat != null,
              )
            : KeyedSubtree(
                key: ValueKey(
                  'zone_${name.split('_').first}_${card.instanceId}',
                ),
                child: _buildPlayCardTile(context, card),
              ),
      ),
    );
    final leaderAndStage = [
      _buildPlayCardTile(context, board.leader),
      place(board.stage, 'stage', words.stage, RealmIcons.castleTurret),
    ];
    final places = TableMetrics.placesFor(
      allowed: catalog.rules.maxCharacters,
      inPlay: board.characters.length,
    );
    final characters = [
      for (var i = 0; i < places; i++)
        place(
          board.characters.elementAtOrNull(i),
          'char_$i',
          '${words.character} ${i + 1}',
          RealmIcons.user,
        ),
    ];
    // The Characters of both players face each other across the middle.
    final rows = stacked
        ? [
            [life, ...leaderAndStage, ...piles],
            characters,
          ]
        : [
            [
              life,
              ...leaderAndStage,
              if (characters.isNotEmpty)
                ZoneDivider(
                  key: ValueKey('corsair_zone_divider_${seat.name}'),
                  height: cardHeight,
                  isOnDesign: mat != null,
                ),
              ...characters,
              Column(spacing: gap, children: piles),
            ],
          ];
    // Fills the board, and scrolls only where that is not possible.
    final boardRows = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: .horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: .center,
            spacing: gap,
            children: [
              for (final row in isBottom ? rows.reversed : rows)
                ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: Row(
                    mainAxisAlignment: .spaceEvenly,
                    spacing: gap,
                    children: row,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    // The half of whoever has the turn is lit up. Over a design, it is a veil:
    // thinner there, and thicker the less the player wants to see of the mat.
    final ground = isActiveSeat
        ? Color.lerp(colors.ground, colors.brandSoft, 0.5)!
        : colors.sunken;
    final veil = look.veil + (isActiveSeat ? 0 : 0.16);
    final zone = AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 12,
        vertical: gap,
      ),
      decoration: BoxDecoration(
        color: mat == null ? ground : ground.withValues(alpha: veil),
        border: Border.symmetric(
          horizontal: BorderSide(
            color: isActiveSeat ? colors.brand : colors.line,
          ),
        ),
      ),
      // A thin line is lost on a design. This one takes no room.
      foregroundDecoration: BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(
            color: colors.brand.withValues(
              alpha: mat != null && isActiveSeat ? 1 : 0,
            ),
            width: 4,
          ),
        ),
      ),
      child: boardRows,
    );
    final zoneBox = OnMat(design: look.isOneMat ? null : mat, child: zone);
    // An Event has no place of its own, and neither has a Character that needs
    // another one to make room.
    return _LandingMark(
      name: '${seat.name}_board',
      isShown: played != null && landing == null && drag.isOverTable,
      isOver: true,
      child: zoneBox,
    );
  }

  /// The card of the hand that the player is about to play.
  CardDefinition? get _dragged {
    final id = drag.play?.id;
    return board.visibleHand
        ?.where((card) => card.instanceId == id)
        .map((card) => catalog.require(card.cardId))
        .firstOrNull;
  }

  Widget _buildPlayCardTile(BuildContext context, CardInstance card) =>
      CardButtons(
        buttons: _buttonsOn(context, card),
        colors: catalog.require(card.cardId).colors,
        rested: card.rested,
        child: _playCardTile(context, card),
      );

  /// What can be done with [card] or has to be answered about it.
  List<CardButton> _buttonsOn(BuildContext context, CardInstance card) {
    final cubit = context.read<TableCubit>();
    if (answersOn == card.instanceId) {
      return switch (_askedOf(active)) {
        ConfirmAbilityPrompt() => [
          CardButton(
            id: 'corsair_use_ability',
            label: 'Activate',
            onPressed: () => _useOffered(context),
          ),
        ],
        ChooseOptionPrompt(:final labels) => [
          for (final (index, label) in labels.indexed)
            CardButton(
              id: 'corsair_option_$index',
              label: label,
              onPressed: () =>
                  unawaited(cubit.submitAction(ChooseOptionAction(index))),
            ),
        ],
        _ => const [],
      };
    }
    if (!hasCardButtons ||
        !isBottom ||
        active.selectedAttackerInstanceId != card.instanceId) {
      return const [];
    }
    final usable = _usableAbilities(active, catalog, card);
    return [
      for (final ability in usable)
        CardButton(
          id: 'corsair_board_activate_${ability.id}',
          // What it costs is on the card. It only tells several of them apart.
          label: usable.length == 1
              ? 'Activate'
              : activateMainLabel(
                  ability,
                  words: catalog.words,
                  alreadyUsed: false,
                ),
          onPressed: () =>
              unawaited(cubit.activateAbility(card.instanceId, ability.id)),
        ),
    ];
  }

  /// Uses the ability that the match offers.
  void _useOffered(BuildContext context) => unawaited(
    context.read<TableCubit>().submitAction(
      const ConfirmAbilityAction(use: true),
    ),
  );

  Widget _playCardTile(BuildContext context, CardInstance card) {
    final projected = active.projectedState;
    final def = catalog.require(card.cardId);
    final power = projected.effectivePower(board.seat, card, catalog);
    final cost = def.cost == null
        ? null
        : projected.effectiveCost(card, catalog);
    final grantedKeywords = projected.grantedKeywords(card, catalog);
    final battle = projected.battle;
    final inBattle =
        battle != null &&
        (battle.attackerInstanceId == card.instanceId ||
            battle.targetInstanceId == card.instanceId);
    final hints = _resolveHints(active, catalog);
    final isSelected =
        active.selectedAttackerInstanceId == card.instanceId ||
        givingTo == card.instanceId ||
        pendingMultiTargets.contains(card.instanceId);
    // An attack that is being aimed already looks like the battle.
    final aimedAt = drag.aimedAt;
    final isAimed =
        aimedAt != null &&
        (aimedAt == card.instanceId || drag.attack?.id == card.instanceId);
    final isHighlighted = !isAimed && _isCardHighlighted(card, hints);
    final canActivate =
        isBottom && _usableAbilities(active, catalog, card).isNotEmpty;
    final tile = EffectAnchor(
      place: .card(card.instanceId),
      child: BoardCardTile(
        key: ValueKey('corsair_card_${card.instanceId}'),
        definition: def,
        words: catalog.words,
        instance: card,
        effectivePower: power,
        effectiveCost: cost,
        grantedKeywords: grantedKeywords,
        width: metrics.cardWidth,
        inPlay: true,
        cue: _cueFor(card),
        selected: isSelected,
        place: placeAmong(pendingMultiTargets, card.instanceId),
        highlighted: isHighlighted,
        faded:
            !isHighlighted &&
            !isSelected &&
            !inBattle &&
            !isAimed &&
            _isChoosing,
        cannotAttack: _cannotAttack(card, def),
        inBattle: inBattle || isAimed,
        isWaiting: answersOn == card.instanceId,
        isAbout:
            answersOn != card.instanceId && _aboutOf(active) == card.instanceId,
        isBlocker: projected.isBlocker(card, catalog),
        onTap: !active.isInteractive
            ? null
            : answersOn == card.instanceId &&
                  _askedOf(active) is ConfirmAbilityPrompt
            // All of the card is as good as the word on it.
            ? () => _useOffered(context)
            : () => onBoardTap(card.instanceId),
        onInspect: () => unawaited(
          showCardInspectorDialog(
            context,
            definition: def,
            words: catalog.words,
            instance: card,
            effectivePower: power,
            effectiveCost: cost,
            grantedKeywords: grantedKeywords,
            canActivateAbilities: canActivate,
            onActivateAbility: canActivate
                ? (abilityId) => unawaited(
                    context.read<TableCubit>().activateAbility(
                      card.instanceId,
                      abilityId,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );

    final hoverable = PreviewOnHover(
      card: PreviewedCard(
        definition: def,
        words: catalog.words,
        power: power,
        cost: cost,
        grantedKeywords: grantedKeywords,
      ),
      child: tile,
    );

    final canAttackFrom =
        isBottom &&
        active.isViewerMainPhase &&
        hints.attackTargetsByAttacker.containsKey(card.instanceId);
    final wrappedSource = canAttackFrom
        ? DragSource(
            drag: drag,
            isUpright: false,
            onStart: onDragStart,
            pick: (_, {required isTouch}) => HeldCard(
              id: card.instanceId,
              targets: hints.attackTargetsByAttacker[card.instanceId],
            ),
            onEnd: () => onDropAttack(card.instanceId),
            child: hoverable,
          )
        : hoverable;

    if (!active.isViewerMainPhase) return wrappedSource;
    return _CardDropTarget(
      active: active,
      catalog: catalog,
      hints: hints,
      card: card,
      isOwn: isBottom,
      child: wrappedSource,
    );
  }

  /// Whether [card] is a Character that can attack nothing in the turn of its
  /// player. In the other turn, it matters only who can block.
  bool _cannotAttack(CardInstance card, CardDefinition def) {
    final projected = active.projectedState;
    if (def.type != .character || projected.activePlayer != board.seat) {
      return false;
    }
    final foe = projected.boardOf(board.seat.opponent);
    return !projected.canAttack(card, catalog) ||
        ![foe.leader, ...foe.characters].any(
          (target) => projected.canBeAttacked(target, catalog, attacker: card),
        );
  }

  /// Why a card is highlighted, in the order of [_isCardHighlighted].
  CardCue _cueFor(CardInstance card) {
    if (isMakingRoom) return .target;
    final projected = active.projectedState;
    if (projected.pendingPrompt != null) return .target;
    if (projected.battle?.step == .block) return .block;
    if (board.seat != projected.viewer.seat) return .target;
    return active.attachingEnergy ? .charge : .attack;
  }

  /// Whether the player has to choose cards of this board, so that the others
  /// step back.
  bool get _isChoosing {
    if (!active.isInteractive) return false;
    if (isMakingRoom || active.attachingEnergy) return isBottom;
    return _askedOf(active) is SelectTargetsPrompt ||
        isBottom &&
            active.isViewerDefending &&
            active.projectedState.battle?.step == .block ||
        !isBottom && _attackerId != null;
  }

  /// The card whose target is being chosen, by a tap or by dragging.
  String? get _attackerId =>
      drag.attack?.id ?? active.selectedAttackerInstanceId;

  bool _isCardHighlighted(CardInstance card, TableLegalHints hints) {
    if (!active.isInteractive) return false;
    if (isMakingRoom) return isBottom && board.characters.contains(card);
    final projected = active.projectedState;
    final viewerSeat = projected.viewer.seat;
    if (viewerSeat == null) return false;
    if (projected.pendingPrompt
        case VisiblePrompt(:final SelectTargetsPrompt prompt)
        when prompt.player == viewerSeat) {
      return _tapped(active) != null &&
          hints.promptTargetIds.contains(card.instanceId);
    }
    final battle = projected.battle;
    if (battle != null &&
        battle.step == .block &&
        battle.defenderSeat == viewerSeat &&
        board.seat == viewerSeat) {
      return hints.blockerIds.contains(card.instanceId);
    }
    if (active.attachingEnergy && board.seat == viewerSeat) {
      return hints.energyTargetIds.contains(card.instanceId);
    }
    if (_attackerId case final attackerId? when board.seat != viewerSeat) {
      return hints.attackTargetsByAttacker[attackerId]?.contains(
            card.instanceId,
          ) ??
          false;
    }
    if (active.isViewerMainPhase && board.seat == viewerSeat) {
      // While a card is dragged, only what is about that one lights up.
      if (drag.held case final held?) {
        return held.isAttack && held.id == card.instanceId;
      }
      return hints.attackTargetsByAttacker.containsKey(card.instanceId);
    }
    return false;
  }
}

/// Lights up the place where a card comes to lie that is being dragged, and
/// more so if letting go would play it.
class const _LandingMark({
  required final String name,
  required final bool isShown,
  required final bool isOver,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Always the same widgets, so that the ones below stay what they are.
    return DecoratedBox(
      key: ValueKey('corsair_landing_$name'),
      position: .foreground,
      decoration: !isShown
          ? const BoxDecoration()
          : BoxDecoration(
              color: colors.ember.withValues(alpha: isOver ? 0.16 : 0),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colors.ember.withValues(alpha: isOver ? 1 : 0.6),
                width: isOver ? 4 : 2,
              ),
            ),
      child: child,
    );
  }
}

class _ZoneSlotSwitcher extends StatelessWidget {
  const _ZoneSlotSwitcher({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.88, end: 1).animate(anim),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

class _LifeColumn extends StatefulWidget {
  const _LifeColumn({
    required this.isMine,
    required this.life,
    required this.catalog,
    required this.width,
    required this.height,
    required this.onInspectFaceUp,
  });

  /// Whether it belongs to the side at the bottom of the table.
  final bool isMine;
  final List<ProjectedLifeSlot> life;
  final CardCatalog catalog;
  final double width;
  final double height;
  final ValueChanged<CardDefinition> onInspectFaceUp;

  @override
  State<_LifeColumn> createState() => _LifeColumnState();
}

class _LifeColumnState extends State<_LifeColumn> {
  Timer? _flashTimer;
  int _flashDelta = 0; // <0 damage, >0 gain, 0 idle.

  @override
  void didUpdateWidget(covariant _LifeColumn oldWidget) {
    super.didUpdateWidget(oldWidget);
    final delta = widget.life.length - oldWidget.life.length;
    if (delta != 0 && !MediaQuery.disableAnimationsOf(context)) {
      _flashTimer?.cancel();
      setState(() => _flashDelta = delta);
      _flashTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted) setState(() => _flashDelta = 0);
      });
    }
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // The words grow with the box, as those on a card do.
    final scale = (widget.width / 68).clamp(0.8, 2.2);
    final mini = ((widget.width - 18) / 5).clamp(7.0, 12.0 * scale);
    final bg = _flashDelta < 0
        ? colors.dangerSoft
        : _flashDelta > 0
        ? colors.emberSoft
        : colors.surface;
    final borderColor = _flashDelta < 0
        ? colors.danger
        : _flashDelta > 0
        ? colors.ember
        : colors.line;
    // The size changes at once, as that of the cards does.
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: AnimatedContainer(
        key: const ValueKey('corsair_life_column'),
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: borderColor,
            width: _flashDelta != 0 ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Column(
            mainAxisAlignment: .spaceBetween,
            children: [
              Text(
                widget.catalog.words.life,
                textScaler: .linear(scale),
                style: context.texts.tiny.copyWith(
                  color: colors.inkSoft,
                  height: 1.1,
                ),
              ),
              Text(
                '${widget.life.length}',
                textScaler: .linear(scale),
                style: context.texts.name.copyWith(
                  fontSize: math.max(24, widget.width * 0.45 / scale),
                  height: 1,
                  color: colors.ink,
                ),
              ),
              Wrap(
                spacing: 2,
                runSpacing: 2,
                alignment: .center,
                children: [
                  for (final slot in widget.life.take(5))
                    if (slot.faceUp &&
                        slot.cardId != null &&
                        widget.catalog[slot.cardId!] != null)
                      GestureDetector(
                        onTap: () => widget.onInspectFaceUp(
                          widget.catalog[slot.cardId!]!,
                        ),
                        child: CardBackTile(
                          isMine: widget.isMine,
                          width: mini,
                          height: mini * 1.45,
                          label: '▲',
                        ),
                      )
                    else
                      CardBackTile(
                        isMine: widget.isMine,
                        width: mini,
                        height: mini * 1.45,
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PendingTriggerQueueTray extends StatelessWidget {
  const _PendingTriggerQueueTray({
    required this.active,
    required this.catalog,
    required this.compact,
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final triggers = active.projectedState.pendingTriggers;
    final labelSmall = context.texts.tiny;

    return Semantics(
      identifier: 'corsair_trigger_queue',
      container: true,
      child: DecoratedBox(
        key: const ValueKey('corsair_trigger_queue'),
        decoration: BoxDecoration(
          color: colors.leafSoft.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.line),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: compact ? 6 : 8,
          ),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: .center,
            children: [
              Row(
                mainAxisSize: .min,
                spacing: 4,
                children: [
                  Icon(
                    RealmIcons.lightning,
                    size: 16,
                    color: colors.onLeafSoft,
                  ),
                  Flexible(
                    child: Text(
                      '${catalog.words.triggers} (${triggers.length})',
                      key: const ValueKey('corsair_trigger_queue_count'),
                      style: context.texts.small.copyWith(
                        color: colors.onLeafSoft,
                        fontWeight: .w700,
                      ),
                    ),
                  ),
                ],
              ),
              for (var i = 0; i < triggers.length; i++)
                Builder(
                  builder: (_) {
                    final t = triggers[i];
                    final hidden =
                        t.abilityId == 'hidden' || t.sourceCardId == null;
                    final fg = hidden ? colors.inkSoft : colors.ink;
                    final text = hidden
                        ? 'Hidden ${catalog.words.trigger.toLowerCase()}'
                        : '${catalog[t.sourceCardId!]?.nameWithId ?? t.sourceCardId!} · ${_abilityTriggerLabel(t.trigger, catalog.words)}';
                    return DecoratedBox(
                      key: ValueKey('corsair_trigger_chip_$i'),
                      decoration: BoxDecoration(
                        color: hidden ? colors.sunken : colors.ground,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: hidden ? colors.lineStrong : colors.line,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: .min,
                          spacing: 4,
                          children: [
                            Text(
                              '#${i + 1}',
                              style: labelSmall.copyWith(
                                color: colors.brand,
                                fontWeight: .w700,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                active.handleOf(t.controller),
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: labelSmall.copyWith(
                                  color: colors.inkSoft,
                                ),
                              ),
                            ),
                            if (hidden)
                              Icon(RealmIcons.eyeSlash, size: 12, color: fg),
                            Flexible(
                              child: Text(
                                text,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: labelSmall.copyWith(
                                  color: fg,
                                  fontWeight: hidden ? .w500 : .w600,
                                  fontStyle: hidden ? .italic : .normal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _abilityTriggerLabel(AbilityTrigger trigger, GameWords words) =>
    switch (trigger) {
      .onPlay => 'On Play',
      .whenAttacking => 'When Attacking',
      .onBlock => 'On Block',
      .onKO => 'On ${words.knockedOut}',
      .activateMain => 'Activate Main',
      .counter => words.counter,
      .lifeTrigger => '${words.life} ${words.trigger}',
      .endOfTurn => 'End of Turn',
      .yourTurnAura => 'Start of Turn',
      .continuous => 'Always',
      .onOpponentAttack => "On Opponent's Attack",
      .onAttacked => 'When Attacked',
      .endOfOpponentTurn => "End of Opponent's Turn",
      .onRested => 'When Rested',
      .onAttackDamage => 'On Damage',
      .onBattleKo || .onCharacterKo => 'After a ${words.knockedOut}',
      .onBattle => 'In Battle',
      .onBattleEnd => 'After Battle',
      .onCharacterLeft => '${words.character} Gone',
      .onCharacterPlayed => '${words.character} Played',
      .onEventPlayed => '${words.event} Used',
      .onLifeLost => '${words.life} Lost',
      .onBlockerUsed => '${words.keyword(.blocker)} Used',
      .onLifeTriggerUsed => '${words.trigger} Used',
      .onEnergyReturned => '${words.energy} Returned',
      .onHandTrashed => 'Hand to ${words.trash}',
      .onDraw => 'After Drawing',
      .onEnergyAttached => '${words.energy} Attached',
      .onGameStart => 'Start of the Match',
      .onDamage => 'After Damage',
      .insteadOfKo ||
      .insteadOfLeaving ||
      .insteadOfRest ||
      .insteadOfDamage => 'Instead',
    };

/// A card that asks something, with its text and the answers, on the lower edge
/// of the table. Where there is a high column beside the table, that asks.
class const _CardQuestionPanel({
  required final String title,
  required final CardDefinition card,
  required final GameWords words,

  /// The part of its text that this is about.
  required final String text,
  required final String? note,
  required final List<Widget> actions,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // On a phone on its side, more of the table is to be seen.
    builder: (context, room) => _panel(context, room.maxHeight < 500 ? 66 : 92),
  );

  Widget _panel(BuildContext context, double cardWidth) => CardPanel(
    title: title,
    note: note,
    actions: actions,
    isLow: true,
    child: Row(
      spacing: 12,
      children: [
        RealmPressable(
          key: const ValueKey('corsair_question_card'),
          onPressed: () =>
              showCardInspectorDialog(context, definition: card, words: words),
          child: Semantics(
            label: 'Inspect ${card.nameWithId}',
            child: LargeCard(definition: card, words: words, width: cardWidth),
          ),
        ),
        Expanded(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: BoardCardTile.heightFor(cardWidth),
            ),
            child: SingleChildScrollView(
              child: Text(text, style: context.texts.body),
            ),
          ),
        ),
      ],
    ),
  );
}

class const _SkipTargetsButton() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_skip_targets',
    child: RealmButton.outline(
      key: const ValueKey('corsair_skip_targets'),
      onPressed: () => unawaited(
        context.read<TableCubit>().submitAction(
          SelectTargetsAction(targetInstanceIds: const []),
        ),
      ),
      child: const Text('Skip'),
    ),
  );
}

/// The abilities of [card], one of the viewer's in play, that can be used now.
List<CardAbility> _usableAbilities(
  TableActive active,
  CardCatalog catalog,
  CardInstance card,
) => [
  if (active.allows(.activate, catalog))
    for (final ability
        in catalog.require(card.cardId).abilitiesFor(.activateMain))
      if (GameEngine(catalog)
          .canActivate(active.projectedState, active.bottomSeat, card, ability))
        ability,
];

/// A button that uses [ability] of [card], for where the card has none on it.
Widget _activateButton(
  BuildContext context,
  TableActive active,
  CardCatalog catalog,
  CardInstance card,
  CardAbility ability,
) {
  final id = 'corsair_board_activate_${ability.id}';
  final canUse = _usableAbilities(active, catalog, card).contains(ability);
  return Semantics(
    identifier: id,
    child: RealmButton.soft(
      key: ValueKey(id),
      onPressed: canUse
          ? () => unawaited(
              context.read<TableCubit>().activateAbility(
                card.instanceId,
                ability.id,
              ),
            )
          : null,
      child: Text(
        activateMainLabel(
          ability,
          words: catalog.words,
          alreadyUsed:
              ability.oncePerTurn &&
              card.usedOncePerTurnAbilityIds.contains(ability.id),
        ),
      ),
    ),
  );
}

/// The card that a question is about, if it is not simply the one that asks:
/// what an effect moves, gives something to, or saves.
String? _aboutOf(TableActive active) => switch (_askedOf(active)) {
  ChooseOptionPrompt(:final targetId) => targetId,
  ConfirmAbilityPrompt(:final trigger) => trigger.saves,
  _ => null,
};

/// The card in play that a question is about, if its answers fit on it.
String? _answersOn(TableActive active, CardButtonsRoom room) {
  final (id, labels) = switch (_askedOf(active)) {
    ConfirmAbilityPrompt(:final trigger) => (
      trigger.sourceInstanceId,
      const ['Activate'],
    ),
    ChooseOptionPrompt(
      :final sourceInstanceId,
      :final targetId,
      :final labels,
    ) =>
      (targetId ?? sourceInstanceId, labels),
    _ => (null, const <String>[]),
  };
  return id != null &&
          active.projectedState.findInPlay(id) != null &&
          room.fits(labels)
      ? id
      : null;
}

/// Whether the card [instanceId] is one of the deck of [seat]. The engine names
/// cards after their seat, so this works for a card that nobody can see too.
bool _isOf(PlayerSeat seat, String instanceId) =>
    instanceId.startsWith('${seat.name}_');

/// The card [instanceId] in play, in a trash, or in the hand of the viewer.
CardInstance? _cardIn(ProjectedGameState state, String instanceId) =>
    state.findInPlay(instanceId)?.$2 ??
    [
      for (final board in [state.p1, state.p2]) ...[
        ...?board.visibleHand,
        ...board.trash,
        for (final slot in board.life)
          if (slot.cardId case final cardId?)
            CardInstance(instanceId: slot.instanceId, cardId: cardId),
      ],
    ].where((c) => c.instanceId == instanceId).firstOrNull;

/// The cards of the hand: side by side while there is room, and then on top of
/// each other, but never so much that one cannot be told or tapped.
class const _HandCards({
  required final TableActive active,

  /// How the player looks at it. The match does not know.
  required final CardSort sort,
  required final CardCatalog catalog,
  required final TableMetrics metrics,

  /// The cards that are chosen for what the match asks.
  required final List<String> chosen,

  /// The card for which a Character has to make room.
  required final String? waiting,

  /// The card that the player drags.
  required final TableDrag drag,
  required final VoidCallback onDragStart,

  /// The player lets go of a card that was dragged.
  required final ValueChanged<String> onDrop,
  required final ValueChanged<String> onPlay,
  required final ValueChanged<String> onPick,
}) extends StatelessWidget {
  bool _isUp(CardInstance card) =>
      active.selectedHandInstanceId == card.instanceId ||
      _aboutOf(active) == card.instanceId ||
      waiting == card.instanceId ||
      chosen.contains(card.instanceId);

  @override
  Widget build(BuildContext context) {
    final projected = active.projectedState;
    final hand = sort.apply(
      active.bottomBoard.visibleHand!,
      catalog,
      costOf: (card) => catalog.require(card.cardId).cost == null
          ? null
          : projected.playCost(active.bottomSeat, card, catalog),
      counterOf: (card) => projected.counterOf(card, catalog),
    );
    final about = _aboutOf(active);
    final width = metrics.handCardWidth;
    if (hand.isEmpty) {
      return SizedBox(
        key: const ValueKey('corsair_hand_sheet'),
        height: metrics.handCardHeight + 8,
        child: Center(child: Text('Hand is empty', style: context.texts.small)),
      );
    }
    return SizedBox(
      key: const ValueKey('corsair_hand_sheet'),
      height: metrics.handCardHeight + 8,
      child: LayoutBuilder(
        builder: (context, box) {
          final step = hand.length < 2
              ? width
              : ((box.maxWidth - 8 - width) / (hand.length - 1)).clamp(
                  math.max(width * 0.6, 48.0),
                  width + 8,
                );
          return Center(
            child: SingleChildScrollView(
              scrollDirection: .horizontal,
              child: SizedBox(
                width: step * (hand.length - 1) + width + 8,
                child: Stack(
                  children: [
                    // Nothing covers the card that a question is about.
                    for (final (i, card) in [
                      ...hand.indexed.where((c) => c.$2.instanceId != about),
                      ...hand.indexed.where((c) => c.$2.instanceId == about),
                    ])
                      AnimatedPositioned(
                        key: ValueKey('hand_place_${card.instanceId}'),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        left: i * step + 4,
                        // The chosen card is lifted out of the hand.
                        top: _isUp(card) ? 0 : 6,
                        child: _handCard(context, card),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _handCard(BuildContext context, CardInstance card) {
    final cubit = context.read<TableCubit>();
    final projected = active.projectedState;
    final words = catalog.words;
    final def = catalog.require(card.cardId);
    final cost = projected.playCost(active.bottomSeat, card, catalog);
    final hints = _resolveHints(active, catalog);
    final canPlay =
        active.allows(.play, catalog) &&
        hints.playableHandIds.contains(card.instanceId);
    final canCounter =
        active.isViewerDefending &&
        projected.battle?.step == .counter &&
        hints.counterHandIds.contains(card.instanceId);
    final asked = _askedOf(active);
    final isAsked =
        _tapped(active)?.candidateInstanceIds.contains(card.instanceId) ??
        false;
    final isChoosing =
        asked is SelectTargetsPrompt ||
        active.isViewerDefending && projected.battle?.step == .counter;
    final isSelected = active.selectedHandInstanceId == card.instanceId;
    // Also while the player's own attack goes on, so that the hand does not
    // light up and go dark again with each one.
    final isTurnToPlay =
        active.isPlaying &&
        projected.phase == .main &&
        projected.activePlayer == active.bottomSeat &&
        (projected
                .turnPhase(catalog.rules)
                ?.actions
                .contains(RulesAction.play) ??
            false) &&
        !isAsked &&
        !isChoosing;
    final lacksEnergy = isTurnToPlay && cost > active.bottomBoard.activeEnergy;
    final tile = PreviewOnHover(
      card: PreviewedCard(definition: def, words: words, cost: cost),
      child: EffectAnchor(
        place: .card(card.instanceId),
        child: BoardCardTile(
          key: ValueKey('corsair_hand_${card.instanceId}'),
          definition: def,
          words: words,
          instance: card,
          effectiveCost: cost,
          counter: projected.counterOf(card, catalog),
          width: metrics.handCardWidth,
          cue: isAsked
              ? .target
              : canCounter
              ? .counter
              : .play,
          selected: _isUp(card),
          isAbout: _aboutOf(active) == card.instanceId,
          place: placeAmong(chosen, card.instanceId),
          highlighted: isAsked || canCounter || canPlay,
          faded: !isAsked && !canCounter && isChoosing,
          dimmed:
              lacksEnergy ||
              isTurnToPlay && active.isViewerMainPhase && !canPlay,
          lacksEnergy: lacksEnergy,
          onTap: !active.isInteractive
              ? null
              : isAsked
              ? () => onPick(card.instanceId)
              // The second tap on a card uses it.
              : isSelected && (canPlay || canCounter)
              ? () => onPlay(card.instanceId)
              : () => cubit.selectHandCard(card.instanceId),
          onInspect: () => unawaited(
            showCardInspectorDialog(
              context,
              definition: def,
              words: words,
              instance: card,
              effectiveCost: cost,
            ),
          ),
        ),
      ),
    );
    if (!canPlay) return tile;
    return DragSource(
      drag: drag,
      isUpright: true,
      onStart: onDragStart,
      pick: (grip, {required isTouch}) => HeldCard(
        id: card.instanceId,
        grip: grip,
        isTouch: isTouch,
        widthInPlay: metrics.cardWidth,
        picture: BoardCardTile(
          definition: def,
          words: words,
          instance: card,
          effectiveCost: cost,
          counter: projected.counterOf(card, catalog),
          width: metrics.handCardWidth,
        ),
      ),
      onEnd: () => onDrop(card.instanceId),
      child: Opacity(
        opacity: drag.held?.id == card.instanceId ? 0.25 : 1,
        child: tile,
      ),
    );
  }
}

/// On a phone: a chosen card of the hand, large enough to read, or only the
/// buttons for a chosen card on the board.
class const _SelectionTray({
  required final TableActive active,
  required final CardCatalog catalog,
  required final ValueChanged<String> onPlay,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final actions = _SelectionActions(
      active: active,
      catalog: catalog,
      onPlay: onPlay,
      isTight: true,
    );
    final inHand = actions.handCard;
    if (inHand != null) {
      return CardPreview(
        key: const ValueKey('corsair_selection_tray'),
        card: PreviewedCard(
          definition: catalog.require(inHand.cardId),
          words: catalog.words,
          cost: active.projectedState.playCost(
            active.bottomSeat,
            inHand,
            catalog,
          ),
        ),
        artWidth: 112,
        wide: true,
        actions: actions,
      );
    }
    if (actions.boardCard == null) return const SizedBox.shrink();
    return Align(
      alignment: .bottomRight,
      widthFactor: 1,
      child: DecoratedBox(
        key: const ValueKey('corsair_selection_tray'),
        decoration: BoxDecoration(
          color: context.colors.raised,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.lineStrong),
        ),
        child: Padding(padding: const EdgeInsets.all(8), child: actions),
      ),
    );
  }
}

/// What can be done with the chosen card.
class const _SelectionActions({
  required final TableActive active,
  required final CardCatalog catalog,

  /// Plays a card of the hand.
  required final ValueChanged<String> onPlay,

  /// Whether there is only room for the buttons that nothing else replaces.
  final bool isTight = false,

  /// Whether the abilities that can be used now are on the card itself. The
  /// others stay here, turned off, so that they do not cover the card for
  /// nothing.
  final bool hasCardButtons = false,
}) extends StatelessWidget {
  CardInstance? get handCard =>
      _findSelectedHand(active.bottomBoard.visibleHand);

  CardInstance? get boardCard => _findSelectedBoardCard();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final projected = active.projectedState;
    final words = catalog.words;
    final selectedHandCard = handCard;
    final selectedHandDef = selectedHandCard == null
        ? null
        : catalog.require(selectedHandCard.cardId);
    final selectedHandCounter = selectedHandCard == null
        ? 0
        : projected.counterOf(selectedHandCard, catalog);
    final isCounterWindow =
        active.isViewerDefending && projected.battle?.step == .counter;
    final selectedBoardCard = boardCard;
    final selectedBoardDef = selectedBoardCard == null
        ? null
        : catalog.require(selectedBoardCard.cardId);
    final selectedBoardAbilities = selectedBoardDef == null
        ? const <CardAbility>[]
        : selectedBoardDef.abilitiesFor(.activateMain);
    final usable = selectedBoardCard == null
        ? const <CardAbility>[]
        : _usableAbilities(active, catalog, selectedBoardCard);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: .end,
      children: [
        if (selectedHandCard != null && selectedHandDef != null)
          if (isCounterWindow)
            Semantics(
              identifier: 'corsair_play_counter',
              child: RealmButton.soft(
                key: const ValueKey('corsair_play_counter'),
                onPressed: () => onPlay(selectedHandCard.instanceId),
                child: Text(
                  selectedHandCounter > 0
                      ? '${words.counter} (+$selectedHandCounter)'
                      : 'Play ${words.counter} ${words.event}',
                ),
              ),
            )
          else if (active.allows(.play, catalog))
            Semantics(
              identifier: 'corsair_play_card',
              child: RealmButton.soft(
                key: const ValueKey('corsair_play_card'),
                onPressed: () => onPlay(selectedHandCard.instanceId),
                child: Text(
                  'Play (${projected.playCost(active.bottomSeat, selectedHandCard, catalog)})',
                ),
              ),
            ),
        if (selectedHandCard != null && selectedHandDef != null)
          RealmButton.outline(
            key: const ValueKey('corsair_inspect_card'),
            onPressed: () => unawaited(
              showCardInspectorDialog(
                context,
                definition: selectedHandDef,
                words: words,
                instance: selectedHandCard,
                effectiveCost: projected.playCost(
                  active.bottomSeat,
                  selectedHandCard,
                  catalog,
                ),
              ),
            ),
            child: const Text('Inspect'),
          ),
        if (selectedBoardCard != null && selectedBoardDef != null) ...[
          if (active.allows(.activate, catalog))
            for (final ability in selectedBoardAbilities)
              if (!hasCardButtons || !usable.contains(ability))
                _activateButton(
                  context,
                  active,
                  catalog,
                  selectedBoardCard,
                  ability,
                ),
          Semantics(
            identifier: 'corsair_inspect_board_card',
            child: RealmButton.outline(
              key: const ValueKey('corsair_inspect_board_card'),
              onPressed: () {
                final boardPower = projected.effectivePower(
                  active.bottomSeat,
                  selectedBoardCard,
                  catalog,
                );
                final boardCost = selectedBoardDef.cost == null
                    ? null
                    : projected.effectiveCost(selectedBoardCard, catalog);
                final boardGranted = projected.grantedKeywords(
                  selectedBoardCard,
                  catalog,
                );
                final canActivate = usable.isNotEmpty;
                unawaited(
                  showCardInspectorDialog(
                    context,
                    definition: selectedBoardDef,
                    words: words,
                    instance: selectedBoardCard,
                    effectivePower: boardPower,
                    effectiveCost: boardCost,
                    grantedKeywords: boardGranted,
                    canActivateAbilities: canActivate,
                    onActivateAbility: canActivate
                        ? (abilityId) => unawaited(
                            cubit.activateAbility(
                              selectedBoardCard.instanceId,
                              abilityId,
                            ),
                          )
                        : null,
                  ),
                );
              },
              child: const Text('Inspect'),
            ),
          ),
        ],
        // Another tap lets go of a card on the board, but uses one of the hand.
        if (selectedHandCard != null || selectedBoardCard != null && !isTight)
          Semantics(
            identifier: 'corsair_unselect',
            child: RealmButton.outline(
              key: const ValueKey('corsair_unselect'),
              onPressed: cubit.clearSelection,
              child: const Text('Unselect'),
            ),
          ),
      ],
    );
  }

  CardInstance? _findSelectedHand(List<CardInstance>? hand) {
    final selectedId = active.selectedHandInstanceId;
    if (hand == null || selectedId == null) {
      return null;
    }
    for (final card in hand) {
      if (card.instanceId == selectedId) {
        return card;
      }
    }
    return null;
  }

  CardInstance? _findSelectedBoardCard() {
    final selectedId = active.selectedAttackerInstanceId;
    if (selectedId == null) {
      return null;
    }
    final found = active.projectedState.findInPlay(selectedId);
    if (found == null || found.$1 != active.bottomSeat) {
      return null;
    }
    return found.$2;
  }
}

class _ReplayDock extends StatelessWidget {
  const _ReplayDock({
    required this.active,
    required this.catalog,
    required this.compact,
    this.review,
  });

  /// Above everything else, or below the buttons where they would not fit.
  final Widget? review;

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cubit = context.read<TableCubit>();
    final step = active.replayStep ?? 0;
    final total = active.replayTotalSteps ?? 0;
    final goesOn = active.replayGoesOn;
    final viewer = active.projectedState.viewer;
    final visibleHand = active.bottomBoard.visibleHand;
    final isShort = review != null && MediaQuery.sizeOf(context).height < 500;
    final hand = visibleHand == null || visibleHand.isEmpty
        ? null
        : SizedBox(
            height: compact ? 116 : 144,
            child: ListView.separated(
              scrollDirection: .horizontal,
              itemCount: visibleHand.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final card = visibleHand[index];
                final def = catalog.require(card.cardId);
                return BoardCardTile(
                  definition: def,
                  words: catalog.words,
                  instance: card,
                  compact: compact,
                  onInspect: () => unawaited(
                    showCardInspectorDialog(
                      context,
                      definition: def,
                      words: catalog.words,
                      instance: card,
                    ),
                  ),
                );
              },
            ),
          );

    return ColoredBox(
      key: const ValueKey('corsair_replay_bar'),
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.line)),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 16,
            vertical: 8,
          ),
          child: Column(
            crossAxisAlignment: .stretch,
            mainAxisSize: .min,
            spacing: 8,
            children: [
              if (!isShort) ...[?review, ?hand],
              if (total > 0)
                Semantics(
                  identifier: 'corsair_replay_slider',
                  child: RealmSlider(
                    key: const ValueKey('corsair_replay_slider'),
                    label: 'Step',
                    value: step.clamp(0, total),
                    max: total,
                    onChanged: cubit.seekReplay,
                  ),
                ),
              Wrap(
                alignment: .spaceBetween,
                crossAxisAlignment: .center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Wrap(
                    crossAxisAlignment: .center,
                    children: [
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_start'),
                        tooltip: 'First Step',
                        icon: const Icon(RealmIcons.skipBack),
                        onPressed: step > 0 ? () => cubit.seekReplay(0) : null,
                      ),
                      Semantics(
                        identifier: 'corsair_replay_prev_turn',
                        child: RealmButton.quiet(
                          key: const ValueKey('corsair_replay_prev_turn'),
                          onPressed: step > 0
                              ? () => cubit.stepReplayTurn(isBack: true)
                              : null,
                          child: const Text(
                            '« Turn',
                            semanticsLabel: 'Previous Turn',
                          ),
                        ),
                      ),
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_prev'),
                        tooltip: 'Previous Step',
                        icon: const Icon(RealmIcons.chevronLeft),
                        onPressed: step > 0 ? () => cubit.stepReplay(-1) : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          // Nobody knows yet how many there will be.
                          goesOn ? 'Step $step' : 'Step $step / $total',
                          key: const ValueKey('corsair_replay_step_label'),
                          style: context.texts.label,
                        ),
                      ),
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_next'),
                        tooltip: 'Next Step',
                        icon: const Icon(RealmIcons.chevronRight),
                        onPressed: step < total || goesOn
                            ? () => cubit.stepReplay(1)
                            : null,
                      ),
                      Semantics(
                        identifier: 'corsair_replay_next_turn',
                        child: RealmButton.quiet(
                          key: const ValueKey('corsair_replay_next_turn'),
                          onPressed: step < total || goesOn
                              ? cubit.stepReplayTurn
                              : null,
                          child: const Text(
                            'Turn »',
                            semanticsLabel: 'Next Turn',
                          ),
                        ),
                      ),
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_end'),
                        tooltip: 'Last Step',
                        icon: const Icon(RealmIcons.skipForward),
                        onPressed: step < total
                            ? () => cubit.seekReplay(total)
                            : null,
                      ),
                      Semantics(
                        identifier: 'corsair_replay_play_pause',
                        child: RealmIconButton(
                          key: const ValueKey('corsair_replay_play_pause'),
                          tooltip: active.replayPlaying
                              ? 'Pause Replay'
                              : 'Play Replay',
                          icon: Icon(
                            active.replayPlaying
                                ? RealmIcons.pause
                                : RealmIcons.play,
                          ),
                          onPressed: total > 0 || goesOn
                              ? cubit.toggleReplayAutoPlay
                              : null,
                        ),
                      ),
                      Semantics(
                        identifier: 'corsair_replay_speed',
                        child: RealmChip.action(
                          key: const ValueKey('corsair_replay_speed'),
                          tooltip: 'Playback speed',
                          onPressed: cubit.toggleReplaySpeed,
                          child: Text('${active.replaySpeed}x'),
                        ),
                      ),
                      if (active.replayRecord case final record?)
                        Semantics(
                          identifier: 'corsair_replay_copy_json',
                          child: RealmIconButton(
                            key: const ValueKey('corsair_replay_copy_json'),
                            tooltip: 'Copy Replay JSON',
                            icon: const Icon(RealmIcons.copy),
                            onPressed: () => unawaited(
                              _copyReplayRecordJson(context, record),
                            ),
                          ),
                        ),
                      Semantics(
                        identifier: 'corsair_replay_import_json',
                        child: RealmIconButton(
                          key: const ValueKey('corsair_replay_import_json'),
                          tooltip: 'Import Replay JSON',
                          icon: const Icon(RealmIcons.fileArrowUp),
                          onPressed: () => unawaited(
                            _openImportReplayDialog(context, cubit),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final (role, label) in const [
                        (ViewerRole.p1, 'P1'),
                        (ViewerRole.p2, 'P2'),
                        (ViewerRole.spectator, 'Spectator'),
                      ])
                        RealmChip(
                          key: ValueKey('corsair_replay_viewer_${role.name}'),
                          selected: viewer == role,
                          onSelected: (_) => cubit.setReplayViewer(role),
                          child: Text(label),
                        ),
                    ],
                  ),
                ],
              ),
              if (isShort) ...[?review, ?hand],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _copyLocalReplayJson(
  BuildContext context,
  TableCubit cubit,
) async {
  final record = cubit.buildLocalReplay();
  if (record == null) {
    return;
  }
  await _copyReplayRecordJson(context, record);
}

Future<void> _copyReplayRecordJson(
  BuildContext context,
  ReplayRecord record,
) async {
  await Clipboard.setData(ClipboardData(text: jsonEncode(record.toJson())));
  if (!context.mounted) {
    return;
  }
  RealmToasts.of(context).show('Replay JSON copied');
}

({ReplayRecord? record, String? error}) _parseAndValidateReplayJson(
  String raw,
  CardCatalog catalog,
) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (record: null, error: 'Paste a Replay JSON payload first.');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException catch (error) {
    return (record: null, error: 'Invalid JSON syntax: ${error.message}');
  }
  if (decoded is! Map) {
    return (record: null, error: 'Replay JSON root must be a JSON object.');
  }
  final jsonMap = <String, Object?>{
    for (final entry in decoded.entries) entry.key.toString(): entry.value,
  };
  final ReplayRecord record;
  try {
    // A match log has the replay inside. Of several, this takes the newest.
    record = jsonMap['format'] is String
        ? matchLogsFromJson(jsonMap).last.record
        : ReplayRecord.fromJson(jsonMap);
  } on FormatException catch (error) {
    return (record: null, error: 'Invalid replay payload: ${error.message}');
    // ReplayRecord.fromJson may throw ArgumentError on invalid values.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (error) {
    return (
      record: null,
      error: 'Invalid replay payload: ${error.message ?? error}',
    );
    // ReplayRecord.fromJson may throw StateError on missing required state.
    // ignore: avoid_catching_errors
  } on StateError catch (error) {
    return (record: null, error: 'Invalid replay payload: ${error.message}');
    // Malformed nested fields may throw TypeError during map decoding.
    // ignore: avoid_catching_errors
  } on TypeError catch (error) {
    return (record: null, error: 'Invalid replay field type: $error');
  }
  return switch (replayToStep(catalog, record, record.actions.length)) {
    EngineErr(:final error) => (
      record: null,
      error:
          'Replay is incompatible with the active card catalog: '
          '${error.message}',
    ),
    EngineOk() => (record: record, error: null),
  };
}

Future<void> _openImportReplayDialog(
  BuildContext context,
  TableCubit cubit,
) async {
  final record = await showRealmDialog<ReplayRecord>(
    context: context,
    builder: (_) => _ImportReplayDialog(catalog: cubit.catalog),
  );
  if (record == null || !context.mounted) {
    return;
  }
  RealmToasts.of(context).clear();
  // A match that was copied on a device is one of its player, who is the first.
  await cubit.loadReplay(record: record, viewer: .p1);
}

class _ImportReplayDialog extends StatefulWidget {
  const _ImportReplayDialog({required this.catalog});

  final CardCatalog catalog;

  @override
  State<_ImportReplayDialog> createState() => _ImportReplayDialogState();
}

class _ImportReplayDialogState extends State<_ImportReplayDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final result = _parseAndValidateReplayJson(
      _controller.text,
      widget.catalog,
    );
    if (result.error != null) {
      setState(() => _error = result.error);
      return;
    }
    Navigator.of(context).pop(result.record);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RealmDialog(
      key: const ValueKey('corsair_import_replay_dialog'),
      title: const Text('Import Replay JSON'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 10,
          children: [
            const Text(
              'Paste a Replay JSON copied from a finished match, or the text of '
              'a match log.',
            ),
            Semantics(
              identifier: 'corsair_import_replay_field',
              child: RealmTextField(
                key: const ValueKey('corsair_import_replay_field'),
                controller: _controller,
                minLines: 4,
                maxLines: 8,
                hint: '{"matchId": "...", "packVersion": "...", ...}',
              ),
            ),
            if (_error case final message?)
              Text(
                message,
                key: const ValueKey('corsair_import_replay_error'),
                style: context.texts.small.copyWith(color: colors.danger),
              ),
          ],
        ),
      ),
      actions: [
        RealmButton.quiet(
          key: const ValueKey('corsair_import_replay_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        Semantics(
          identifier: 'corsair_import_replay_submit',
          child: RealmButton(
            key: const ValueKey('corsair_import_replay_submit'),
            onPressed: _submit,
            child: const Text('Load Replay'),
          ),
        ),
      ],
    );
  }
}

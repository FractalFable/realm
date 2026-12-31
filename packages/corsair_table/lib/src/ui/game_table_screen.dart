import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/coach_cubit.dart';
import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import '../cubit/teacher_cubit.dart';
import '../look/design_paint.dart';
import '../look/match_look.dart';
import '../look/player_look.dart';
import '../look/player_looks.dart';
import '../sharing/match_sharing.dart';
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
import 'coach.dart';
import 'deck_dialog.dart';
import 'edge_shapes.dart';
import 'energy_gauge.dart';
import 'energy_pool.dart';
import 'energy_pool_art.dart';
import 'floating_window.dart';
import 'hand_row.dart';
import 'life_area.dart';
import 'log_text.dart';
import 'match_end_dialog.dart';
import 'open_hand.dart';
import 'priority_mark.dart';
import 'reactions.dart';
import 'replay_flags.dart';
import 'report_problem_dialog.dart';
import 'table_dialogs.dart';
import 'table_effects.dart';
import 'table_treasures.dart';
import 'table_zones.dart';
import 'teacher.dart';
import 'waiting_ring.dart';
import 'wheel_listener.dart';
import 'whole_screen.dart';

part 'energy_giving.dart';
part 'energy_holding.dart';
part 'table_bars.dart';
part 'table_edges.dart';
part 'table_notes.dart';
part 'tap_choices.dart';
part 'watch_view.dart';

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

/// The question where a Character goes that an effect has just played.
ChooseOptionPrompt? _placedIn(TableActive active) => switch (_askedOf(active)) {
  final ChooseOptionPrompt prompt when prompt.spots != null => prompt,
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
    this.openCoach,
    this.lesson,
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

  /// Opens the bot that advises a player who wants that, in the matches on this
  /// device.
  final OpenCoach? openCoach;

  /// How that bot teaches in a lesson, or `null` for any other match.
  final LessonHelp? lesson;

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
        child: TableLookScope(
          table: active,
          child: CoachScope(
            openCoach: openCoach,
            lesson: lesson,
            storage: storage,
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
          // A phone on its side is lower than this.
          child: SingleChildScrollView(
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

class _ActivePlaymatState extends State<_ActivePlaymat>
    with _EnergyHolding, _TapChoices, _WatchView {
  final List<String> _pendingMultiTargets = [];
  int? _lastPromptSequence;

  /// The card for which the player is choosing how much Energy it gets.
  String? _givingTo;
  bool _actionLogOpen = false;

  /// Whether the log is in a window on top of the table, where there is room.
  bool _actionLogFloats = false;

  /// How the player looks at their hand, and at a trash. It stays on until they
  /// choose something else.
  late CardSort _handSort = .recall(widget.storage, 'hand');
  late CardSort _trashSort = .recall(widget.storage, 'trash');

  @override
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
      _actionLogFloats = false;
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
    if (_roomFor == null && _unconfirmed?.choice == .makeRoom) {
      _unconfirmed = null;
    }
    if (!attachingEnergy) {
      _givingTo = null;
    } else if (!oldWidget.active.attachingEnergy && _held == 0) {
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
    if (_drag.isOverTable && _play(id, spot: _drag.spot)) {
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
  /// why it cannot be played. A Character goes to [spot], or to the first free
  /// one. Returns whether the match has been asked.
  bool _play(String card, {int? spot}) {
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
      setState(() {
        _roomFor = card;
        _unconfirmed = null;
      });
      return false;
    }
    unawaited(
      context.read<TableCubit>().submitAction(
        active.isViewerDefending
            ? PlayCounterCardAction(handInstanceId: card)
            : PlayCardAction(handInstanceId: card, spot: spot),
      ),
    );
    return true;
  }

  /// Puts the Character that the match asks about on [spot].
  void _place(ChooseOptionPrompt placed, int spot) {
    final index = placed.spots!.indexOf(spot);
    if (index < 0 || _isPaused) return;
    unawaited(
      context.read<TableCubit>().submitAction(
        ChooseOptionAction(index, spot: spot),
      ),
    );
    _pauseTaps();
  }

  /// Plays the chosen card of the hand to [spot].
  void _playTo(int spot) {
    if (_placedIn(widget.active) case final placed?) {
      return _place(placed, spot);
    }
    final card = widget.active.selectedHandInstanceId;
    if (card != null && !_isPaused) _play(card, spot: spot);
  }

  /// Plays [card] of the hand with one tap.
  void _playAtOnce(String card) {
    if (!_isPaused && _play(card)) _pauseTaps();
  }

  /// What the coach says now, if the player has one at this table.
  late CoachState _coach;

  /// Turns the coach on or off. `null` where there can be none.
  VoidCallback? _toggleCoach;

  /// Whether the coach is a teacher, and what it explains now.
  bool _isLesson = false;
  TeacherMoment? _moment;

  bool get _isCoached => _toggleCoach != null && _coach is! CoachOff;

  /// The cards that the first idea of the coach is about.
  Set<String> get _ideaCards => _isCoached
      ? _coach.adviceFor(widget.active)?.best.cards ?? const {}
      : const {};

  @override
  Widget build(BuildContext context) {
    final coach = context.watch<CoachCubit>();
    _coach = coach.state;
    _isLesson = coach.lesson != null;
    _moment = context.watch<TeacherCubit>().state;
    _toggleCoach = coach.canCoach(widget.active) ? coach.toggle : null;
    return CallbackShortcuts(
      bindings: {
        // Whoever still holds it from something else does not mean the turn.
        const SingleActivator(LogicalKeyboardKey.space, includeRepeats: false):
            _onSpaceShortcut,
        const SingleActivator(LogicalKeyboardKey.keyE): _onEnergyShortcut,
        const SingleActivator(LogicalKeyboardKey.keyA, includeRepeats: false):
            _onAllEnergyShortcut,
        const SingleActivator(LogicalKeyboardKey.keyL): _onActionLogShortcut,
        const SingleActivator(LogicalKeyboardKey.keyD, includeRepeats: false):
            _onDeckShortcut,
        const SingleActivator(LogicalKeyboardKey.keyM, includeRepeats: false):
            _onMarkShortcut,
        const SingleActivator(LogicalKeyboardKey.keyF, includeRepeats: false):
            _onWatchViewShortcut,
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
              besidesTable: _widthBesidesTable,
              builder: _buildScaffold,
            ),
          ),
        ),
      ),
    );
  }

  /// Whether there is room for a review beside the table, and for the log in a
  /// window on top of it.
  static bool _hasRoomBeside(Size page) =>
      TableMetrics.hasRail(page) && page.width >= 1180 && page.height >= 560;

  /// Whether everything that is no card is beside the cards on their mats, and
  /// not in a column. Who only watches, or steps through a replay, has more to
  /// read than to do.
  @override
  bool _hasEdges(Size page) =>
      TableMetrics.hasRoomyRail(page) &&
      _isSeated(widget.active) &&
      _TableEdges.fits(MediaQuery.textScalerOf(context).scale(10) / 10);

  static const _reviewWidth = 320.0;

  /// How much of the page on the right is not for the table.
  @override
  double _widthBesidesTable(Size page) {
    if (!TableMetrics.hasRail(page)) return 0;
    if (_onlyCards) return _WatchEdge.columnWidth;
    // Nothing else may be here that opens and closes during a match: the cards
    // would change their size and place each time.
    final hasColumn = _hasRoomBeside(page) && _review(isCompact: false) != null;
    return (_hasEdges(page) ? 0 : _SideRail.widthFor(page.width)) +
        (hasColumn ? _reviewWidth : 0);
  }

  /// A match that two bots still play has nothing to review yet, and somebody
  /// who sees no hand must not read about one.
  Widget? _review({required bool isCompact}) =>
      !_onlyCards &&
          widget.active.mode == .replay &&
          widget.active.replayRecord != null &&
          !widget.active.replayGoesOn &&
          (widget.active.topBoard.visibleHand != null ||
              widget.active.bottomBoard.visibleHand != null ||
              !context.read<TableCubit>().isWatchingBots)
      ? widget.reviewBuilder?.call(context, widget.active, isCompact: isCompact)
      : null;

  /// With [isNews], the end of the match is told by [MatchEndNotice] first.
  Widget _buildScaffold({required bool isNews}) => RealmPage(
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, page) => _withHeldEnergy(page.biggest, [
          Positioned.fill(child: _page(page.biggest, isNews: isNews)),
          if (_givingTo case final id?)
            Positioned.fill(
              child: AboveTableEffects(
                child: _energyGauge(id) ?? const SizedBox.shrink(),
              ),
            ),
        ]),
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
      onGive: (amount) => _sendEnergy(id, amount),
    );
  }

  Widget _page(Size page, {required bool isNews}) {
    final active = widget.active;
    final catalog = widget.catalog;
    final hasRail = TableMetrics.hasRail(page);
    final isRoomy = TableMetrics.hasRoomyRail(page);
    final hasRoomBeside = _hasRoomBeside(page);
    final floatsLog = _actionLogFloats && hasRoomBeside;
    final review = hasRoomBeside ? _review(isCompact: false) : null;
    final textScale = MediaQuery.textScalerOf(context).scale(10) / 10;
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
    // Whoever plays needs no column: what they do is on the cards, and the rest
    // is beside them.
    final hasEdges = _hasEdges(page);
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
      hasMarkButton: hasEdges || hasRail && _SideRail.hasRoomToMark(page.width),
      onToggleCoach: _toggleCoach,
      isCoached: _isCoached,
      isLesson: _isLesson,
      hasCoachButton: hasEdges,
      // A replay has it beside its other controls.
      onWatchView: active.mode == .replay || _isSeated(active)
          ? null
          : _toggleWatchView,
    );
    final lineHeight = !_isLesson
        ? CoachLine.heightFor(textScale)
        : hasEdges
        ? TeacherLine.heightBetweenBoards
        : TeacherLine.heightFor(textScale, isLow: page.height < 500);
    final coachLine = !_isCoached
        ? null
        : _isLesson
        ? SizedBox(
            height: lineHeight,
            child: TeacherLine(table: active, catalog: catalog),
          )
        : CoachLine(table: active);
    // Beside the boards there is a line for it, and otherwise it needs one.
    final coachStrip = coachLine == null || hasEdges
        ? null
        : Padding(padding: const EdgeInsets.all(2), child: coachLine);
    final coachHeight = coachLine == null ? 0.0 : lineHeight + 4;
    // The bars are always as high, so the cards stay as large.
    final room = hasRail
        ? Size(
            page.width - _widthBesidesTable(page),
            page.height - (coachStrip == null ? 0 : coachHeight),
          )
        : Size(
            page.width,
            page.height -
                (_onlyCards
                    ? 2 * _WatchEdge.lineHeight
                    : _TopBar.height + _BottomBar.heightFor(textScale)) -
                coachHeight,
          );
    final edge = hasEdges ? _TableEdges.widthFor(page.width) : 0.0;
    final besides = 2 * edge;
    final metrics = TableMetrics.fit(
      hasEdges
          ? Size(room.width - besides, room.height - _TableEdges.bandHeight)
          : room,
      textScale: textScale,
      isPhone: !hasRail,
      places: TableMetrics.placesFor(allowed: catalog.rules.maxCharacters),
      hands: _onlyCards && active.bottomBoard.visibleHand == null ? 0 : 1,
      minCardWidth: _onlyCards ? _WatchEdge.minCardWidth : null,
    );
    // Small cards only have room for a word that says what can be used. Without
    // the column beside the table, nothing would say what a question is about.
    final cardButtons = isRoomy
        ? CardButtonsRoom.on(metrics.cardWidth, textScale: textScale)
        : null;
    final answersOn = cardButtons == null
        ? const <String>{}
        : _answersOn(active, cardButtons, catalog.words);
    // Between the boards, a question covers no card.
    final isOnLine =
        hasEdges &&
        switch (_askedOf(active)) {
          ConfirmAbilityPrompt(others: []) => true,
          ChooseOptionPrompt(spots: _?) => true,
          ChooseOptionPrompt(:final labels) => _TableEdges.fitsOnLine(
            labels,
            room.width - besides,
            textScale: textScale,
          ),
          _ => false,
        };
    final panel = _panel(
      isRoomy: hasEdges ? answersOn.isNotEmpty || isOnLine : isRoomy,
      isOnCard: answersOn.isNotEmpty,
      isTall: !hasEdges && page.height >= 760,
    );
    final status = _statusOf(
      context,
      active: active,
      catalog: catalog,
      chosen: _pendingMultiTargets,
      onConfirm: _confirmMultiTargets,
      confirmButton: _confirmButton,
      onToken: _handleBoardCardTap,
      chosenToken: _unconfirmed?.id,
      onCancelRoom: _roomFor == null
          ? null
          : () => setState(() {
              _roomFor = null;
              _unconfirmed = null;
            }),
      onLeave: widget.onBack,
      isNews: isNews,
      isGiving: _givingTo != null,
      onPutBack: _held > 0 ? _putEnergyBack : null,
      onTakeAll: _onTakeAll,
      isOnPanel: panel != null,
      isOnCard: answersOn.isNotEmpty,
      isPhone: !hasRail,
      hasRoundButton: hasEdges,
    );
    final table = _buildTable(
      pageMetrics: metrics,
      hasCardButtons: cardButtons != null,
      answersOn: answersOn,
      isCompact: !hasRail,
      hasTray: !isRoomy,
      edge: edge,
      review: hasRoomBeside ? null : _review(isCompact: true),
    );
    final noteHeight = page.height * 0.45;
    final note = switch (_moment) {
      final moment? when _isCoached => Align(
        alignment: .topCenter,
        child: TeacherNoteCard(
          note: noteOn(moment, active, catalog),
          onClose: context.read<TeacherCubit>().dismiss,
        ),
      ),
      _ => null,
    };
    // The bar with the powers is among what is at the edges.
    final arrow = Positioned.fill(child: BattleArrow(active: active));
    final isArrowAbove = LookScope.of(context).isArrowAbove;
    if (_onlyCards) {
      return _watchPage(table, isColumn: hasRail, floatsLog: floatsLog);
    }
    if (hasRail) {
      // The panel can be over the line of the coach, so it brings its own.
      final space = Size(room.width - besides, room.height);
      final panelSize = panel == null || !isRoomy
          ? space
          : _panelSize(space, textScale);
      final panelSide = edge + (space.width - panelSize.width) / 2;
      return CardPreviewHost(
        isEnabled: _canPreview,
        above: floatsLog,
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: _below(
                coachStrip,
                Stack(
                  children: [
                    Positioned.fill(child: table),
                    if (!isArrowAbove) arrow,
                    if (hasEdges)
                      Positioned.fill(
                        child: _TableEdges(
                          active: active,
                          catalog: catalog,
                          status: status,
                          icons: icons,
                          isOnPanel: panel != null,
                          isHolding: _held > 0,
                          handSort: _handSort,
                          onSortHand: _sortHand,
                          onPlay: _play,
                          pool: _energyPool(page),
                          onTakeAll: _onTakeAll,
                          treasures: widget.treasures,
                          onOpenTreasures: onOpenTreasures,
                          width: edge,
                          middle:
                              (page.height - metrics.handCardHeight - 16) / 2,
                          band: _TableEdges.bandHeight,
                          coach: panel == null ? coachLine : null,
                          coachHeight: lineHeight,
                          onBack: widget.onBack,
                          nowMs: widget.nowMs,
                        ),
                      ),
                    if (isArrowAbove) arrow,
                    if (panel != null)
                      Positioned(
                        left: panelSide,
                        right: panelSide,
                        bottom: 0,
                        height: math.min(
                          panelSize.height + (hasEdges ? coachHeight : 0),
                          room.height,
                        ),
                        child: AboveTableEffects(
                          child: CoachOnPanel(
                            line: hasEdges ? coachLine : null,
                            child: panel,
                          ),
                        ),
                      ),
                    if (note != null)
                      Positioned(
                        top: 8,
                        right: edge + 8,
                        width: math.min(space.width - 16, 460),
                        height: noteHeight,
                        child: AboveTableEffects(child: note),
                      ),
                    // An error is in the column beside the table here.
                    if (_flagNote(active) case final flagNote?)
                      Positioned.fill(
                        child: AboveTableEffects(
                          child: Align(
                            alignment: .topCenter,
                            child: Padding(
                              padding: const .all(8),
                              child: ReplayFlagNote(note: flagNote),
                            ),
                          ),
                        ),
                      ),
                    if (floatsLog) Positioned.fill(child: _logWindow(edge)),
                  ],
                ),
              ),
            ),
            if (review != null) SizedBox(width: _reviewWidth, child: review),
            if (!hasEdges)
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
                  pool: _energyPool(page),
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
    // The notes are on the boards, so the hand and the bar below are left out.
    final notesEnd =
        _BottomBar.heightFor(textScale) +
        (active.bottomBoard.visibleHand == null
            ? 0
            : metrics.handCardHeight + 8);
    return CardPreviewHost(
      isEnabled: _canPreview,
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
          ?coachStrip,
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
                      pool: _energyPool(page),
                      onPutBack: _held > 0 ? _putEnergyBack : null,
                      onTakeAll: _onTakeAll,
                      phoneEdge: MediaQuery.paddingOf(context).bottom,
                    ),
                  ],
                ),
                arrow,
                if (panel != null)
                  Positioned.fill(
                    key: const ValueKey('corsair_phone_panel'),
                    child: AboveTableEffects(child: panel),
                  ),
                // A panel leaves it no room here. The line above has it, too.
                if (note != null && panel == null)
                  Positioned(
                    top: 4,
                    left: 4,
                    right: 4,
                    height: noteHeight,
                    child: AboveTableEffects(child: note),
                  ),
                if (active.reconnecting ||
                    active.errorBanner != null ||
                    _flagNote(active) != null)
                  Positioned.fill(
                    key: const ValueKey('corsair_table_notes'),
                    bottom: notesEnd,
                    child: AboveTableEffects(
                      child: _TableNotes(
                        active: active,
                        // A question is over the middle.
                        isAtTop: panel != null || active.mode == .replay,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The [table] of somebody who wants to see nothing but the match.
  Widget _watchPage(
    Widget table, {
    required bool isColumn,
    required bool floatsLog,
  }) {
    final active = widget.active;
    _WatchEdge edge({required bool isTop}) => _WatchEdge(
      active: active,
      catalog: widget.catalog,
      isTop: isTop,
      isColumn: isColumn,
      onClose: _toggleWatchView,
      nowMs: widget.nowMs,
    );
    // What went wrong comes over the cards, so that they stay where they are.
    final cards = Stack(
      children: [
        Positioned.fill(child: table),
        Positioned.fill(child: BattleArrow(active: active)),
        Positioned.fill(child: _TableNotes(active: active, isAtTop: true)),
        if (floatsLog) Positioned.fill(child: _logWindow(0)),
      ],
    );
    return Listener(
      onPointerHover: _onPointerMove,
      child: CardPreviewHost(
        isEnabled: _canPreview && !_isPointerParked,
        above: floatsLog,
        child: isColumn
            ? Row(
                crossAxisAlignment: .stretch,
                children: [
                  Expanded(child: cards),
                  SizedBox(
                    width: _WatchEdge.columnWidth,
                    child: Column(
                      children: [
                        Expanded(child: edge(isTop: true)),
                        Expanded(child: edge(isTop: false)),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: .stretch,
                children: [
                  edge(isTop: true),
                  Expanded(child: cards),
                  edge(isTop: false),
                ],
              ),
      ),
    );
  }

  /// The log on top of the table. It starts over the side of the opponent, and
  /// next to the icons and the round button at the [edge], not over them.
  Widget _logWindow(double edge) => FloatingWindow(
    name: 'log',
    storage: widget.storage,
    isSeeThrough: _drag.isHeld || _held > 0,
    initialPlace: (room) => Rect.fromLTWH(
      // Wide enough for each group of filters to be one row.
      room.width - edge - 8 - 396,
      8,
      396,
      math.max(room.height * 0.42, 340),
    ),
    builder: (context, handle) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ActionLogSheet(
        entries: widget.active.projectedState.log,
        p1Handle: widget.active.p1Handle,
        p2Handle: widget.active.p2Handle,
        viewerSeat: widget.active.ownSeat,
        words: widget.catalog.words,
        cards: LogCards(
          catalog: widget.catalog,
          match: widget.active.projectedState,
        ),
        titleBuilder: handle,
        onClose: () => setState(() => _actionLogFloats = false),
      ),
    ),
  );

  /// [child], with [line] above it if there is one.
  static Widget _below(Widget? line, Widget child) => Column(
    crossAxisAlignment: .stretch,
    children: [
      ?line,
      Expanded(key: const ValueKey('corsair_below_coach'), child: child),
    ],
  );

  void _sortHand(CardSort sort) {
    setState(() => _handSort = sort);
    sort.keep(widget.storage, 'hand');
  }

  /// Both boards and the hand, and nothing else.
  Widget _buildTable({
    required TableMetrics pageMetrics,
    required bool hasCardButtons,
    required Set<String> answersOn,
    required bool isCompact,
    required bool hasTray,
    required double edge,
    required Widget? review,
  }) {
    final active = widget.active;
    final catalog = widget.catalog;
    final isReplay = active.mode == .replay;
    _BoardZoneSection board({
      required TableMetrics metrics,
      required bool isBottom,
    }) => _BoardZoneSection(
      active: active,
      board: isBottom ? active.bottomBoard : active.topBoard,
      handle: isBottom ? active.bottomHandle : active.topHandle,
      catalog: catalog,
      compact: isCompact,
      metrics: metrics,
      hasCardButtons: hasCardButtons,
      answersOn: answersOn,
      isBottom: isBottom,
      edge: edge,
      pendingMultiTargets: _pendingMultiTargets,
      unconfirmed: _unconfirmed?.id,
      isMakingRoom: _roomFor != null,
      givingTo: _givingTo,
      ideaCards: _ideaCards,
      held: _held,
      heldOver: _heldOver,
      isHeldByTouch: _pointer.value.isTouch,
      onWheel: _onWheel,
      unanswered: _unanswered,
      onGiveEnergy: _sendEnergy,
      drag: _drag,
      onDragStart: _startDrag,
      onDropAttack: _dropAttack,
      onBoardTap: _handleBoardCardTap,
      onSpotTap: _playTo,
      trashSort: _trashSort,
      // The next time a trash is opened, it is sorted like that.
      onSortTrash: (sort) {
        setState(() => _trashSort = sort);
        sort.keep(widget.storage, 'trash');
      },
    );
    final hand = isReplay && _onlyCards
        ? null
        : isReplay
        // On a phone on its side, half of the room is for the table.
        ? ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height / 2,
            ),
            child: SingleChildScrollView(
              child: _ReplayDock(
                active: active,
                compact: isCompact,
                review: review,
                onWatchView: _toggleWatchView,
              ),
            ),
          )
        : active.bottomBoard.visibleHand == null
        ? null
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: math.max(edge, 4),
              vertical: 4,
            ),
            child: _HandCards(
              active: active,
              catalog: catalog,
              metrics: pageMetrics,
              sort: _handSort,
              chosen: _pendingMultiTargets,
              waiting: _roomFor,
              unconfirmed: _unconfirmed?.id,
              ideaCards: _ideaCards,
              drag: _drag,
              onDragStart: _startDrag,
              onDrop: _dropHandCard,
              onPlay: _play,
              onPlayAtOnce: _playAtOnce,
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
                // In a replay, each hand that is seen lies on its side of the
                // table, and the cards fit into what the buttons and the review
                // leave.
                final open = {
                  if (isReplay)
                    for (final board in [active.topBoard, active.bottomBoard])
                      if (board.visibleHand != null) board.seat,
                };
                final metrics = isReplay
                    ? TableMetrics.fit(
                        box.biggest,
                        hands: open.length,
                        minCardWidth: _onlyCards
                            ? _WatchEdge.minCardWidth
                            : null,
                        textScale:
                            MediaQuery.textScalerOf(context).scale(10) / 10,
                        isPhone: isCompact,
                        places: TableMetrics.placesFor(
                          allowed: catalog.rules.maxCharacters,
                        ),
                      )
                    : pageMetrics;
                Widget? hand(PlayerSeat seat) => !open.contains(seat)
                    ? null
                    : OpenHand(
                        key: ValueKey('corsair_open_hand_${seat.name}'),
                        state: active.projectedState,
                        seat: seat,
                        handle: seat == active.ownSeat
                            ? null
                            : active.handleOf(seat),
                        catalog: catalog,
                        metrics: metrics,
                      );
                final hands = open.length * OpenHand.heightFor(metrics);
                final height = math.max(
                  (box.maxHeight - hands) / 2,
                  metrics.boardHeight +
                      (edge > 0 ? _TableEdges.bandHeight / 2 : 0),
                );
                // Where the upper board starts.
                final top = open.contains(active.topSeat)
                    ? OpenHand.heightFor(metrics)
                    : 0.0;
                final look = LookScope.of(context);
                return SingleChildScrollView(
                  child: OnMat(
                    design: look.isOneMat ? look.mine.mat : null,
                    child: Stack(
                      fit: .passthrough,
                      children: [
                        Positioned(
                          top: top,
                          left: 0,
                          right: 0,
                          height: height * 2,
                          child: Column(
                            crossAxisAlignment: .stretch,
                            children: [
                              for (final seat in [
                                active.topSeat,
                                active.bottomSeat,
                              ])
                                Expanded(
                                  child: _BoardGround(
                                    key: ValueKey(
                                      'corsair_ground_${seat.name}',
                                    ),
                                    isBottom: seat == active.bottomSeat,
                                    hasTurn:
                                        active.projectedState.activePlayer ==
                                        seat,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // On the ground and below the cards, which keep their
                        // colors.
                        Positioned.fill(
                          child: PriorityMark(
                            seat: active.actingSeat,
                            bottomSeat: active.bottomSeat,
                            top: top,
                            boardHeight: height,
                            edge: edge,
                          ),
                        ),
                        Column(
                          crossAxisAlignment: .stretch,
                          children: [
                            ?hand(active.topSeat),
                            for (final isBottom in const [false, true])
                              SizedBox(
                                height: height,
                                child: board(
                                  metrics: metrics,
                                  isBottom: isBottom,
                                ),
                              ),
                            ?hand(active.bottomSeat),
                          ],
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
          bottom: 6 + (hasHandCard ? pageMetrics.handCardHeight + 12 : 0),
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
    if (_usesPool) {
      _takeEnergy();
      return;
    }
    context.read<TableCubit>().toggleAttachEnergyMode();
  }

  void _onAllEnergyShortcut() {
    if (_isTextInputFocused()) return;
    _onTakeAll?.call();
  }

  void _onActionLogShortcut() {
    if (_isTextInputFocused()) return;
    unawaited(_toggleActionLog());
  }

  void _onDeckShortcut() {
    if (_isTextInputFocused()) return;
    deckOpener(context, widget.active)?.call();
  }

  void _onMarkShortcut() {
    if (_isTextInputFocused()) return;
    final cubit = context.read<TableCubit>();
    if (widget.active.mode == .replay) {
      unawaited(flagReplayStep(context, cubit));
    } else {
      markMoment(context, cubit);
    }
  }

  void _onWatchViewShortcut() {
    if (_isTextInputFocused()) return;
    _toggleWatchView();
  }

  void _onEscapeShortcut() {
    if (_isTextInputFocused()) return;
    if (_onlyCards) return _toggleWatchView();
    _letGo();
  }

  /// Ends whatever the player has begun with a card, without doing it.
  void _letGo() {
    if (_drag.isHeld) return _drag.goBack();
    if (_held > 0) return _putEnergyBack();
    if (_roomFor != null || _unconfirmed != null) {
      setState(() {
        _roomFor = null;
        _unconfirmed = null;
      });
    }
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
    if (context.size case final size? when _hasRoomBeside(size)) {
      setState(() => _actionLogFloats = !_actionLogFloats);
      return;
    }
    if (_actionLogOpen) return;
    _actionLogOpen = true;
    try {
      final active = widget.active;
      await showActionLogSheet(
        context,
        match: active.projectedState,
        p1Handle: active.p1Handle,
        p2Handle: active.p2Handle,
        viewerSeat: active.ownSeat,
        catalog: widget.catalog,
        artBuilder: CardArtScope.maybeOf(context),
        updates: context
            .read<TableCubit>()
            .stream
            .where((state) => state is TableActive)
            .map((state) => (state as TableActive).projectedState),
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
  Widget? _panel({
    required bool isRoomy,
    required bool isTall,
    required bool isOnCard,
  }) {
    final active = widget.active;
    final catalog = widget.catalog;
    final words = catalog.words;
    final prompt = _askedOf(active);
    void submit(GameAction action) =>
        unawaited(context.read<TableCubit>().submitAction(action));
    void submitAtOnce(GameAction action) {
      submit(action);
      _pauseTaps();
    }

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
          ideaCards: _ideaCards,
          note: switch (togetherLabel(pendingEffect).trim()) {
            '' => null,
            final label => label,
          },
          onConfirm: (ids) =>
              submit(SelectTargetsAction(targetInstanceIds: ids)),
          onFull: _isOneTap(maxTargets > 1 ? .several : .elsewhere)
              ? (ids) =>
                    submitAtOnce(SelectTargetsAction(targetInstanceIds: ids))
              : null,
          isPaused: () => _isPaused,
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
          ideaCards: _ideaCards,
          min: 1,
          max: 1,
          note: picksLeft > 1 ? 'Up to $picksLeft more' : null,
          confirmLabel: 'Take',
          onConfirm: (ids) =>
              submit(SelectRevealedCardAction(chosenInstanceId: ids.single)),
          onFull: _isOneTap(.search)
              ? (ids) => submitAtOnce(
                  SelectRevealedCardAction(chosenInstanceId: ids.single),
                )
              : null,
          isPaused: () => _isPaused,
          skip: Semantics(
            identifier: 'corsair_take_none',
            child: InkButton(
              key: const ValueKey('corsair_take_none'),
              kind: .no,
              onPressed: () => submit(const SelectRevealedCardAction()),
              child: const Text('Take None'),
            ),
          ),
        ),
      final ArrangeCardsPrompt prompt => ArrangeCards(
        key: key,
        prompt: prompt,
        catalog: catalog,
        pileSize: _pileSizeOf(prompt),
        onDone: submit,
      ),
      LifeTriggerPrompt(:final lifeCard) when !isRoomy || !isTall => _question(
        prompt,
        key: key,
        card: catalog.require(lifeCard.cardId),
        isTrigger: true,
      ),
      ConfirmAbilityPrompt(:final all, others: [_, ...], :final canRefuseAny)
          when !isOnCard =>
        CardPicker(
          key: key,
          title: _whichFirst,
          catalog: catalog,
          // One card can have several of them.
          cards: {
            for (final (index, trigger) in all.indexed)
              '$index': CardInstance(
                instanceId: '$index',
                cardId: trigger.sourceCardId,
              ),
          },
          captions: {
            for (final (index, trigger) in all.indexed)
              '$index': _whichOf(active, all, trigger, words),
          },
          eligible: {for (var i = 0; i < all.length; i++) '$i'},
          min: 1,
          max: 1,
          confirmLabel: 'Activate',
          onConfirm: (ids) => submit(
            ConfirmAbilityAction(use: true, index: int.parse(ids.single)),
          ),
          skip: canRefuseAny ? _skipAllButton(context) : null,
        ),
      ConfirmAbilityPrompt(:final trigger, others: []) when !isRoomy =>
        _question(
          prompt,
          key: key,
          card: catalog.require(trigger.sourceCardId),
        ),
      ChooseOptionPrompt(:final sourceInstanceId, :final abilityId, spots: null)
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

  /// How many cards the pile has that [prompt] is about.
  int _pileSizeOf(ArrangeCardsPrompt prompt) {
    final board = widget.active.projectedState.boardOf(prompt.owner);
    return prompt.life ? board.lifeCount : board.deckCount;
  }

  /// How large the panel is, in the [room] that there is: only as wide as its
  /// cards, and so low that the table stays in sight above a few of them. The
  /// fewer they are, the larger is each.
  Size _panelSize(Size room, double textScale) {
    final prompt = _askedOf(widget.active);
    final (count, piles) = switch (prompt) {
      SelectTargetsPrompt(:final candidateInstanceIds) => (
        candidateInstanceIds.length,
        1,
      ),
      SelectFromRevealedPrompt(:final revealedCards) => (
        revealedCards.length,
        1,
      ),
      ConfirmAbilityPrompt(:final all) => (all.length, 1),
      // Each pile has a place at its end. A single card has only buttons.
      final ArrangeCardsPrompt prompt =>
        prompt.cards.length > 1 &&
                ArrangeCards.splits(prompt, pileSize: _pileSizeOf(prompt))
            ? (prompt.cards.length + 1, 2)
            : (prompt.cards.length, 1),
      _ => (0, 0),
    };
    if (count == 0) return room;
    final isOneTap =
        prompt is SelectFromRevealedPrompt && _isOneTap(.search) ||
        prompt is SelectTargetsPrompt &&
            prompt.maxTargets == 1 &&
            _isOneTap(.elsewhere);
    // The title, the text of a card or the words above each, and the buttons.
    final besides =
        102 +
        40 * textScale +
        CardPicker.textHeight(isOneTap: isOneTap) * textScale;
    final inside = room.width - CardPanel.sides;
    final least = room.height * 0.21;
    final most = math.min(
      room.height * (0.21 + 0.02 * (5 - count).clamp(0, 3)),
      (room.height * 0.6 - besides) / BoardCardTile.ratio,
    );
    final wanted = math.max(least, most).clamp(120, 320);
    final columns = math.max(1, (inside + 8) ~/ (wanted + 8));
    final rows = (count / columns).ceil() * piles;
    final low = rows * (wanted * BoardCardTile.ratio + 12) + besides;
    final height = low > room.height * 0.65 ? room.height : low;
    // A question about a single ability has its own width.
    if (prompt case ConfirmAbilityPrompt(others: [])) {
      return Size(room.width, height);
    }
    final width = cardWidthFor(
      count,
      Size(inside, (height - besides) / piles - 12),
    );
    final inRow = math.max(1, math.min(count, (inside + 8) ~/ (width + 8)));
    // Of all ways to have as many rows, the narrowest one is taken.
    final lines = (count / inRow).ceil();
    final perRow = (count / lines).ceil();
    return Size(
      math.min(
        room.width,
        math.max(
          CardPanel.leastWidth * textScale,
          perRow * (width + 8) - 8 + CardPanel.sides,
        ),
      ),
      math.min(
        height,
        lines * piles * (width * BoardCardTile.ratio + 12) + besides,
      ),
    );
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
      isTrigger: isTrigger,
      note: prompt is LifeTriggerPrompt ? card.nameWithId : null,
      actions: buttons,
    );
  }

  void _toggleMultiTarget(
    String instanceId, {
    required SelectTargetsPrompt prompt,
  }) {
    final SelectTargetsPrompt(:candidateInstanceIds, :minTargets, :maxTargets) =
        prompt;
    var isAdded = false;
    setState(() {
      if (_pendingMultiTargets.contains(instanceId)) {
        _pendingMultiTargets.remove(instanceId);
      } else if (_pendingMultiTargets.length < maxTargets &&
          _fitTogether([..._pendingMultiTargets, instanceId])) {
        _pendingMultiTargets.add(instanceId);
        isAdded = true;
      }
    });
    if (isAdded &&
        _isOneTap(.several) &&
        isFullChoice(
          _pendingMultiTargets,
          candidates: candidateInstanceIds,
          min: minTargets,
          max: maxTargets,
          fits: _fitTogether,
        )) {
      _confirmMultiTargets();
      _pauseTaps();
    }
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
    if (_isPaused) return;
    final active = widget.active;
    if (_roomFor != null) {
      if (active.bottomBoard.characters.any(
        (c) => c.instanceId == instanceId,
      )) {
        _tapOne(instanceId);
      }
      return;
    }
    // Where a picker has all candidates, only it keeps what is chosen.
    final asked = _askedOf(active);
    if (_placedIn(active) case final placed?) {
      final board = active.bottomBoard;
      final index = board.characters.indexWhere(
        (card) => card.instanceId == instanceId,
      );
      if (index >= 0) _place(placed, board.characterSpots[index]);
      return;
    }
    if (asked is SelectTargetsPrompt && _tapped(active) == null) return;
    if (asked case final SelectTargetsPrompt prompt
        when prompt.maxTargets > 1) {
      if (prompt.candidateInstanceIds.contains(instanceId)) {
        _toggleMultiTarget(instanceId, prompt: prompt);
      }
      return;
    }
    if (_held > 0) return _giveHeld(instanceId);
    if (active.attachingEnergy) {
      final hints = _resolveHints(active, widget.catalog);
      if (!hints.energyTargetIds.contains(instanceId)) return;
      if (_canGive(instanceId)) {
        setState(() => _givingTo = instanceId == _givingTo ? null : instanceId);
        return;
      }
    }
    _tapOne(instanceId);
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
    required this.isBrief,
    required this.count,
    required this.maxLines,
  });

  final String message;

  /// Cuts a long message off where the other controls need the room.
  final int maxLines;

  /// See [TableActive.isErrorBrief].
  final bool isBrief;

  /// See [TableActive.errorCount].
  final int count;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _GoesAway(
      message: isBrief ? message : null,
      count: count,
      onGone: onDismiss,
      child: ColoredBox(
        key: const ValueKey('corsair_error_banner'),
        color: colors.dangerSoft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Icon(RealmIcons.warning, color: colors.onDangerSoft),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  child: Text(
                    message,
                    maxLines: maxLines,
                    overflow: .ellipsis,
                    style: context.texts.small.copyWith(
                      color: colors.onDangerSoft,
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
      ),
    );
  }
}

/// What the cards of one side lie on.
class const _BoardGround({
  required final bool isBottom,
  required final bool hasTurn,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final look = LookScope.of(context);
    final mat = look.isOneMat ? look.mine.mat : look.side(isMine: isBottom).mat;
    // The half of whoever has the turn is lit up. Who has to act now is another
    // question, and PriorityMark answers it. Over a design, it is a veil:
    // thinner there, and thicker the less the player wants to see of the mat.
    final ground = hasTurn
        ? Color.lerp(colors.ground, colors.brandSoft, 0.5)!
        : colors.sunken;
    final veil = look.veil + (hasTurn ? 0 : 0.16);
    return OnMat(
      design: look.isOneMat ? null : mat,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: mat == null ? ground : ground.withValues(alpha: veil),
          border: Border.symmetric(horizontal: BorderSide(color: colors.line)),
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
    required this.edge,
    required this.pendingMultiTargets,
    required this.unconfirmed,
    required this.isMakingRoom,
    required this.givingTo,
    required this.held,
    required this.heldOver,
    required this.isHeldByTouch,
    required this.onWheel,
    required this.unanswered,
    required this.onGiveEnergy,
    required this.drag,
    required this.onDragStart,
    required this.onDropAttack,
    required this.onBoardTap,
    required this.onSpotTap,
    required this.trashSort,
    required this.onSortTrash,
    required this.ideaCards,
  });

  final TableActive active;
  final ProjectedPlayerBoard board;
  final String handle;
  final CardCatalog catalog;
  final bool compact;
  final TableMetrics metrics;

  /// Whether all that a card can do is on the card itself. Otherwise the cards
  /// are small, and once one is chosen, its buttons are elsewhere.
  final bool hasCardButtons;

  /// The card with the buttons that answer the question of the match. It can be
  /// one of the opponent.
  final Set<String> answersOn;
  final bool isBottom;

  /// How much room the cards leave on each side. If there is any, they also
  /// leave a line between the boards.
  final double edge;
  final List<String> pendingMultiTargets;

  /// The one card that is chosen, but not confirmed.
  final String? unconfirmed;

  /// Whether one of the player's Characters has to make room for another one.
  final bool isMakingRoom;

  /// The card for which the player is choosing how much Energy it gets.
  final String? givingTo;

  /// The cards that the coach has an idea about.
  final Set<String> ideaCards;

  /// How much Energy the player holds, and the card that the pointer is on.
  final int held;
  final String? heldOver;
  final bool isHeldByTouch;
  final void Function(PointerScrollEvent event, {String? card}) onWheel;

  /// The Energy that a card has got, but not by the word of the match yet.
  final ({String id, int amount})? unanswered;
  final void Function(String id, int amount) onGiveEnergy;

  /// The card that the player drags.
  final TableDrag drag;
  final VoidCallback onDragStart;

  /// The player lets go of the arrow from a card.
  final ValueChanged<String> onDropAttack;
  final ValueChanged<String> onBoardTap;

  /// The player taps a free place, while a Character of the hand is chosen or
  /// the match asks where one goes.
  final ValueChanged<int> onSpotTap;

  /// How the player looks at the cards of a trash.
  final CardSort trashSort;
  final ValueChanged<CardSort> onSortTrash;

  @override
  Widget build(BuildContext context) {
    final words = catalog.words;

    final look = LookScope.of(context);
    // What the cards of this side lie on.
    final mat = look.isOneMat ? look.mine.mat : look.side(isMine: isBottom).mat;

    final TableMetrics(:stacked, :gap, :sideWidth, :cardHeight) = metrics;
    final seat = board.seat;
    final life = EffectAnchor(
      place: .life(seat),
      child: LifeArea(
        life: board.life,
        catalog: catalog,
        isMine: isBottom,
        width: sideWidth,
        height: cardHeight,
        onInspect: (def) => unawaited(
          showCardInspectorDialog(context, definition: def, words: words),
        ),
      ),
    );
    // The opponent's stays closed.
    final onOpenDeck = isBottom ? deckOpener(context, active) : null;
    final pileHeight = stacked ? cardHeight : (cardHeight - gap) / 2;
    final topOfTrash = catalog[board.trash.lastOrNull?.cardId ?? ''];
    final trash = CardPile(
      key: ValueKey('corsair_trash_${board.seat.name}'),
      label: words.trash,
      words: words,
      count: board.trash.length,
      width: sideWidth,
      height: pileHeight,
      top: topOfTrash,
      onPressed: () => unawaited(
        showTrashViewerDialog(
          context,
          title:
              '${active.ownSeat == board.seat ? 'Your' : handle} ${words.trash}',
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
        child: Semantics(
          identifier: onOpenDeck == null ? null : 'corsair_deck_pile',
          tooltip: onOpenDeck == null ? null : 'Look through the deck',
          child: CardPile(
            key: ValueKey('corsair_deck_${seat.name}'),
            label: 'Deck',
            words: words,
            isMine: isBottom,
            count: board.deckCount,
            width: sideWidth,
            height: pileHeight,
            onPressed: onOpenDeck,
          ),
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
    final isFull = board.characters.length >= catalog.rules.maxCharacters;
    final landing = switch (played) {
      .stage => 'stage',
      .character when !isFull => 'char_${drag.spot ?? board.firstFreeSpot}',
      _ => null,
    };
    // Each free place can be chosen for a Character of the hand.
    final canPlace = isBottom && !isFull && _isCharacterChosen;
    final choosesSpot = canPlace || played == .character && !isFull;
    // Or for one that an effect has just played.
    final askedSpots = isBottom ? _placedIn(active)?.spots : null;
    bool isOffered(int spot) => askedSpots?.contains(spot) ?? choosesSpot;
    Widget place(
      CardInstance? card,
      String name,
      String label,
      IconData icon, {
      int? spot,
      VoidCallback? onPlace,
    }) => _LandingMark(
      name: '${seat.name}_$name',
      isShown:
          name == landing || spot != null && card == null && isOffered(spot),
      isOver: name == landing && drag.isOverTable,
      child: _ZoneSlotSwitcher(
        size: Size(metrics.cardWidth, metrics.cardHeight),
        child: card == null
            ? EmptySlot(
                key: ValueKey('zone_empty_$name'),
                label: label,
                icon: icon,
                metrics: metrics,
                isOnDesign: mat != null,
                onPlace: onPlace,
                identifier: 'corsair_place_$name',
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
    final places = TableMetrics.placesOn(
      board,
      allowed: catalog.rules.maxCharacters,
    );
    final characters = [
      for (var i = 0; i < places; i++)
        _spotAnchor(
          i,
          place(
            board.laidOn(i),
            'char_$i',
            '${words.character} ${i + 1}',
            RealmIcons.user,
            spot: i,
            onPlace: canPlace || (askedSpots?.contains(i) ?? false)
                ? () => onSpotTap(i)
                : null,
          ),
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

    // What it lies on is below the light of PriorityMark, see _BoardGround.
    final zone = Padding(
      // As wide as the lines at the edges of the ground.
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Padding(
        padding: edge > 0
            ? EdgeInsets.fromLTRB(
                edge,
                gap + (isBottom ? _TableEdges.bandHeight / 2 : 0),
                edge,
                gap + (isBottom ? 0 : _TableEdges.bandHeight / 2),
              )
            : EdgeInsets.symmetric(horizontal: compact ? 6 : 12, vertical: gap),
        child: boardRows,
      ),
    );
    // An Event has no place of its own, and neither has a Character that needs
    // another one to make room.
    return _LandingMark(
      name: '${seat.name}_board',
      isShown: played != null && landing == null && drag.isOverTable,
      isOver: true,
      child: zone,
    );
  }

  /// Tells where the place [index] for a Character is. Cards are only carried to
  /// the side at the bottom.
  Widget _spotAnchor(int index, Widget child) =>
      isBottom ? EffectAnchor(place: .spot(index), child: child) : child;

  /// Whether the player has chosen a Character of the hand that can be played.
  bool get _isCharacterChosen {
    final id = active.selectedHandInstanceId;
    final card = board.visibleHand
        ?.where((card) => card.instanceId == id)
        .firstOrNull;
    return card != null &&
        active.isInteractive &&
        active.allows(.play, catalog) &&
        catalog.require(card.cardId).type == .character &&
        _resolveHints(active, catalog).playableHandIds.contains(id);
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
        place: .card(card.instanceId),
        isAsked: answersOn.contains(card.instanceId),
        isChosen: active.selectedAttackerInstanceId == card.instanceId,
        rested: card.rested,
        isSmall: !hasCardButtons,
        child: _playCardTile(context, card),
      );

  /// What can be done with [card] or has to be answered about it.
  List<CardButton> _buttonsOn(BuildContext context, CardInstance card) {
    final cubit = context.read<TableCubit>();
    if (answersOn.contains(card.instanceId)) {
      return switch (_askedOf(active)) {
        final ConfirmAbilityPrompt asked => [
          for (final (index, label) in _offersOn(
            asked,
            card.instanceId,
            catalog.words,
          ))
            CardButton(
              id: index == 0
                  ? 'corsair_use_ability'
                  : 'corsair_use_ability_$index',
              label: label,
              onPressed: () => _useOffered(context, index),
            ),
        ],
        ChooseOptionPrompt(:final labels) => [
          for (final (index, label) in labels.indexed)
            CardButton(
              id: 'corsair_option_$index',
              label: label,
              isRefusal: _kindOfOption(label) == .no,
              onPressed: () =>
                  unawaited(cubit.submitAction(ChooseOptionAction(index))),
            ),
        ],
        _ => const [],
      };
    }
    // A tap on a card of this side means something else while one is chosen.
    if (!isBottom || _isChoosing || givingTo != null) return const [];
    final isChosen = active.selectedAttackerInstanceId == card.instanceId;
    if (isChosen && !hasCardButtons) return const [];
    final usable = _usableAbilities(active, catalog, card);
    final def = catalog.require(card.cardId);
    // Also when the others are used up: which one is left?
    final hasSeveral = def.abilitiesFor(.activateMain).length > 1;
    // A small card has no room to say which one is left.
    final asksWhich =
        usable.length > 1 || usable.isNotEmpty && hasSeveral && !hasCardButtons;
    if (asksWhich && !isChosen) {
      // Which one is asked once the card is chosen, and not on all of it before.
      return [
        CardButton(
          id: 'corsair_board_abilities',
          label: 'Activate',
          onPressed: () => onBoardTap(card.instanceId),
        ),
      ];
    }
    return [
      for (final ability in usable)
        CardButton(
          id: 'corsair_board_activate_${ability.id}',
          // What it costs is on the card. It only tells several of them apart.
          label: hasSeveral
              ? activateMainLabel(
                  ability,
                  card: def,
                  words: catalog.words,
                  alreadyUsed: false,
                  isBrief: true,
                )
              : 'Activate',
          onPressed: () =>
              unawaited(cubit.activateAbility(card.instanceId, ability.id)),
        ),
    ];
  }

  /// Uses the ability [index] of those that the match offers.
  void _useOffered(BuildContext context, int index) {
    final isOrder = switch (_askedOf(active)) {
      ConfirmAbilityPrompt(others: [_, ...]) => true,
      _ => false,
    };
    unawaited(
      context.read<TableCubit>().submitAction(
        ConfirmAbilityAction(use: true, index: isOrder ? index : null),
      ),
    );
  }

  /// Which ability a tap on the card [id] uses, if it is the only one there.
  int? _offeredOn(String id) => switch (_askedOf(active)) {
    final ConfirmAbilityPrompt asked when answersOn.contains(id) =>
      switch (_offersOn(asked, id, catalog.words)) {
        [(final index, _)] => index,
        _ => null,
      },
    _ => null,
  };

  Widget _playCardTile(BuildContext context, CardInstance card) {
    final projected = active.projectedState;
    final def = catalog.require(card.cardId);
    // How the card looks. What can be done with it is up to the match.
    final (seen, face) = switch (unanswered) {
      (:final id, :final amount) when id == card.instanceId => (
        projected.ifGiven(board.seat, id, amount),
        card.copyWith(attachedEnergy: card.attachedEnergy + amount),
      ),
      _ => (projected, card),
    };
    final power = seen.effectivePower(board.seat, face, catalog);
    final cost = def.cost == null ? null : seen.effectiveCost(face, catalog);
    final grantedKeywords = seen.grantedKeywords(face, catalog);
    final battle = projected.battle;
    final inBattle =
        battle != null &&
        (battle.attackerInstanceId == card.instanceId ||
            battle.targetInstanceId == card.instanceId);
    final hints = _resolveHints(active, catalog);
    final isSelected =
        active.selectedAttackerInstanceId == card.instanceId ||
        givingTo == card.instanceId ||
        unconfirmed == card.instanceId ||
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
        instance: face,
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
        isWaiting: answersOn.contains(card.instanceId),
        isAbout:
            !answersOn.contains(card.instanceId) &&
            (_aboutOf(active) == card.instanceId ||
                switch (_askedOf(active)) {
                  ConfirmAbilityPrompt(:final trigger) =>
                    trigger.savesToo.contains(card.instanceId),
                  _ => false,
                }),
        isBlocker: projected.isBlocker(card, catalog),
        isIdea: ideaCards.contains(card.instanceId),
        onTap: !active.isInteractive
            ? null
            : switch (_offeredOn(card.instanceId)) {
                // All of the card is as good as the word on it.
                final index? => () => _useOffered(context, index),
                null => () => onBoardTap(card.instanceId),
              },
        onInspect: () => unawaited(
          showCardInspectorDialog(
            context,
            definition: def,
            words: catalog.words,
            instance: face,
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
        // A click that slips a little still gives it to the card.
        held == 0 &&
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
      held: heldOver == card.instanceId ? held : 0,
      isHeldByTouch: isHeldByTouch,
      onWheel: isBottom
          ? (event) => onWheel(event, card: card.instanceId)
          : null,
      onGive: (amount) => onGiveEnergy(card.instanceId, amount),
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
  const _ZoneSlotSwitcher({required this.size, required this.child});

  /// How large [child] is. What it replaces can have another size, if the room
  /// for the table changed at the same time, and must not push the rest away.
  final Size size;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox.fromSize(
      size: size,
      child: AnimatedSwitcher(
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
        layoutBuilder: (current, previous) => Stack(
          clipBehavior: .none,
          children: [
            for (final child in [...previous, ?current])
              OverflowBox(
                key: child.key,
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: child,
              ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class _PendingTriggerQueueTray extends StatelessWidget {
  const _PendingTriggerQueueTray({
    required this.active,
    required this.catalog,
    required this.compact,
    this.isNarrow = false,
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;

  /// Whether each trigger has more lines, because they are short.
  final bool isNarrow;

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
                        child: isNarrow
                            ? Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text:
                                          '#${i + 1} ${active.handleOf(t.controller)} ',
                                      style: TextStyle(color: colors.inkSoft),
                                    ),
                                    TextSpan(text: text),
                                  ],
                                ),
                                maxLines: 4,
                                overflow: .ellipsis,
                                style: labelSmall.copyWith(
                                  color: fg,
                                  fontWeight: .w600,
                                ),
                              )
                            : Row(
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
                                    Icon(
                                      RealmIcons.eyeSlash,
                                      size: 12,
                                      color: fg,
                                    ),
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

/// A small picture of a card that asks something. It gets large below the mouse,
/// and a tap opens it.
class const _QuestionCard({
  required final CardDefinition card,
  required final GameWords words,
  required final double width,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => PreviewOnHover(
    card: PreviewedCard(definition: card, words: words),
    child: RealmPressable(
      key: const ValueKey('corsair_question_card'),
      onPressed: () =>
          showCardInspectorDialog(context, definition: card, words: words),
      child: Semantics(
        label: 'Inspect ${card.nameWithId}',
        // Its parts are made for a larger one.
        child: SizedBox(
          width: width,
          height: BoardCardTile.heightFor(width),
          child: FittedBox(
            child: LargeCard(
              definition: card,
              words: words,
              width: math.max(width, 92),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A card that asks something, with the answers, on the lower edge of the table.
/// Where there is room for it between the boards or in a column, that asks.
class const _CardQuestionPanel({
  required final String title,
  required final CardDefinition card,
  required final GameWords words,

  /// Whether this is about its trigger, and not about the rest of its text.
  required final bool isTrigger,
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
      mainAxisAlignment: .center,
      spacing: 12,
      children: [
        _QuestionCard(card: card, words: words, width: cardWidth),
        // A Life card is news, and only its trigger counts. The player knows
        // the others.
        if (isTrigger)
          Expanded(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: BoardCardTile.heightFor(cardWidth),
              ),
              child: SingleChildScrollView(
                // In the colors of the panel.
                child: Builder(
                  builder: (context) => TriggerText(
                    card.triggerText,
                    words: words,
                    style: context.texts.body,
                  ),
                ),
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
    child: InkButton(
      key: const ValueKey('corsair_skip_targets'),
      kind: .no,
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
          card: catalog.require(card.cardId),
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

/// The cards in play that have the answers to a question on them, or none if
/// they do not all fit there.
Set<String> _answersOn(
  TableActive active,
  CardButtonsRoom room,
  GameWords words,
) {
  final labels = switch (_askedOf(active)) {
    final ConfirmAbilityPrompt asked => {
      for (final trigger in asked.all)
        trigger.sourceInstanceId: [
          for (final (_, label) in _offersOn(
            asked,
            trigger.sourceInstanceId,
            words,
          ))
            label,
        ],
    },
    ChooseOptionPrompt(
      :final sourceInstanceId,
      :final targetId,
      :final labels,
      spots: null,
    ) =>
      {targetId ?? sourceInstanceId: labels},
    _ => const <String, List<String>>{},
  };
  return labels.entries.every(
        (card) =>
            active.projectedState.findInPlay(card.key) != null &&
            room.fits(card.value),
      )
      ? labels.keys.toSet()
      : const {};
}

/// Leaves it to the match where a Character goes that an effect plays.
const _keepSpot = 'Pick for Me';

/// The answer for that: where the match has it comes last.
ChooseOptionAction _keptSpot(ChooseOptionPrompt placed) => ChooseOptionAction(
  placed.labels.length - 1,
  spot: placed.spots?.lastOrNull,
);

const _whichFirst = 'Which ability goes first?';

/// The abilities of the card [id] that [asked] offers, by their place in it, with
/// what their buttons say.
List<(int, String)> _offersOn(
  ConfirmAbilityPrompt asked,
  String id,
  GameWords words,
) {
  final here = [
    for (final (index, trigger) in asked.all.indexed)
      if (trigger.sourceInstanceId == id) (index, trigger.trigger),
  ];
  final isSame = here.map((offer) => offer.$2).toSet().length < here.length;
  return [
    for (final (place, (index, trigger)) in here.indexed)
      (
        index,
        here.length == 1
            ? 'Activate'
            : '${_abilityTriggerLabel(trigger, words)}'
                  '${isSame ? ' ${place + 1}' : ''}',
      ),
  ];
}

/// What tells [trigger] from the others of [all] that look the same.
String _whichOf(
  TableActive active,
  List<PendingTrigger> all,
  PendingTrigger trigger,
  GameWords words,
) {
  final label = _abilityTriggerLabel(trigger.trigger, words);
  final same = [
    for (final t in all)
      if (t.sourceCardId == trigger.sourceCardId) t,
  ];
  if (same.length == 1) return label;
  final place = active.projectedState
      .boardOf(trigger.controller)
      .characters
      .indexWhere((card) => card.instanceId == trigger.sourceInstanceId);
  final isTwice = same.any(
    (t) =>
        !identical(t, trigger) &&
        t.sourceInstanceId == trigger.sourceInstanceId,
  );
  return place < 0 || isTwice
      ? '$label · ${same.indexOf(trigger) + 1} of ${same.length}'
      : '$label · Place ${place + 1} on the table';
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

/// The cards of the hand, all of them in sight.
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

  /// The one card that is chosen for what the match asks, but not confirmed.
  required final String? unconfirmed,

  /// The cards that the coach has an idea about.
  required final Set<String> ideaCards,

  /// The card that the player drags.
  required final TableDrag drag,
  required final VoidCallback onDragStart,

  /// The player lets go of a card that was dragged.
  required final ValueChanged<String> onDrop,
  required final ValueChanged<String> onPlay,

  /// The same for a card that was not chosen before.
  required final ValueChanged<String> onPlayAtOnce,
  required final ValueChanged<String> onPick,
}) extends StatelessWidget {
  bool _isUp(CardInstance card) =>
      active.selectedHandInstanceId == card.instanceId ||
      _aboutOf(active) == card.instanceId ||
      waiting == card.instanceId ||
      unconfirmed == card.instanceId ||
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
    if (hand.isEmpty) {
      return SizedBox(
        key: const ValueKey('corsair_hand_sheet'),
        height: metrics.handCardHeight + 8,
        child: Center(child: Text('Hand is empty', style: context.texts.small)),
      );
    }
    final cards = {for (final card in hand) card.instanceId: card};
    // While cards are there to be tapped, a finger only looks for one.
    final isPicking = active.isInteractive && _tapped(active) != null;
    return SizedBox(
      key: const ValueKey('corsair_hand_sheet'),
      height: metrics.handCardHeight + 8,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: HandRow(
          ids: [...cards.keys],
          cardWidth: metrics.handCardWidth,
          open: about ?? active.selectedHandInstanceId ?? waiting,
          isUp: (id) => _isUp(cards[id]!),
          // Nothing covers the card that a question is about.
          front: about,
          isCarrying: drag.play != null,
          staysOpen: isPicking,
          onSlide: (id) {
            if (isPicking || active.selectedHandInstanceId == id) return;
            context.read<TableCubit>().selectHandCard(id);
          },
          cardBuilder: (id) => _handCard(context, cards[id]!),
        ),
      ),
    );
  }

  /// The places on the player's board that a Character can go to.
  Set<int> get _freeSpots {
    final board = active.bottomBoard;
    final allowed = catalog.rules.maxCharacters;
    if (board.characters.length >= allowed) return const {};
    final places = TableMetrics.placesOn(board, allowed: allowed);
    return {
      for (var i = 0; i < places; i++)
        if (board.characterOn(i) == null) i,
    };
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
    final canUse = canPlay || canCounter;
    final isOneTap =
        LookScope.of(context).isOneTap(canCounter ? .counter : .play) &&
        // Whoever gives Energy only missed the card for it.
        !active.attachingEnergy;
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
          isIdea: ideaCards.contains(card.instanceId),
          isUsedAtOnce: isOneTap,
          onTap: !active.isInteractive
              ? null
              : isAsked
              ? () => onPick(card.instanceId)
              : canUse && isOneTap
              ? () => onPlayAtOnce(card.instanceId)
              // The second tap on a card uses it.
              : isSelected && canUse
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
        spots: def.type == .character ? _freeSpots : const {},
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
    required this.compact,
    required this.onWatchView,
    this.review,
  });

  /// Leaves only the cards on the page.
  final VoidCallback onWatchView;

  /// Above everything else, or below the buttons where they would not fit.
  final Widget? review;

  final TableActive active;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cubit = context.read<TableCubit>();
    final step = active.replayStep ?? 0;
    final total = active.replayTotalSteps ?? 0;
    final goesOn = active.replayGoesOn;
    final side = cubit.isWatchingBots ? 'Bot' : 'Player';
    final viewer = active.projectedState.viewer;
    final isShort = review != null && MediaQuery.sizeOf(context).height < 500;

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
              if (!isShort) ?review,
              if (total > 0)
                Semantics(
                  identifier: 'corsair_replay_slider',
                  child: RealmSlider(
                    key: const ValueKey('corsair_replay_slider'),
                    label: 'Step',
                    value: step.clamp(0, total),
                    max: total,
                    onChanged: cubit.seekReplay,
                    marks: [
                      for (final flag in active.replayFlags.all) flag.step,
                    ],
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
                      _PlayPauseButton(active: active),
                      Semantics(
                        identifier: 'corsair_replay_speed',
                        child: RealmChip.action(
                          key: const ValueKey('corsair_replay_speed'),
                          tooltip: 'Playback speed',
                          onPressed: cubit.toggleReplaySpeed,
                          child: Text('${active.replaySpeed}x'),
                        ),
                      ),
                      ReplayFlagButtons(active: active),
                      _WatchViewButton(isOn: false, onPressed: onWatchView),
                      if (active.replayRecord?.checkpoints.isNotEmpty ?? false)
                        Semantics(
                          identifier: 'corsair_replay_checkpoints',
                          child: RealmIconButton(
                            key: const ValueKey('corsair_replay_checkpoints'),
                            tooltip: 'Go to a checkpoint',
                            icon: const Icon(RealmIcons.flagPennant),
                            onPressed: () => unawaited(
                              showReplayCheckpoints(context, cubit),
                            ),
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
                    runSpacing: 6,
                    children: [
                      for (final (name, label, role, isOpen) in [
                        ('p1', '$side 1', ViewerRole.p1, false),
                        ('p2', '$side 2', ViewerRole.p2, false),
                        ('spectator', 'Spectator', ViewerRole.spectator, false),
                        ('both', 'Both Hands', ViewerRole.spectator, true),
                      ])
                        Semantics(
                          identifier: 'corsair_replay_viewer_$name',
                          child: RealmChip(
                            key: ValueKey('corsair_replay_viewer_$name'),
                            selected:
                                viewer == role && active.hasOpenHands == isOpen,
                            onSelected: (_) =>
                                cubit.setReplayViewer(role, openHands: isOpen),
                            child: Text(label),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (isShort) ?review,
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

({ReplayRecord? record, MatchRecord? log, String? error})
_parseAndValidateReplayJson(String raw, CardCatalog catalog) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return (
      record: null,
      log: null,
      error: 'Paste a Replay JSON payload first.',
    );
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid JSON syntax: ${error.message}',
    );
  }
  if (decoded is! Map) {
    return (
      record: null,
      log: null,
      error: 'Replay JSON root must be a JSON object.',
    );
  }
  final jsonMap = <String, Object?>{
    for (final entry in decoded.entries) entry.key.toString(): entry.value,
  };
  final ReplayRecord record;
  MatchRecord? log;
  try {
    // A match log has the replay inside. Of several, this takes the newest.
    log = jsonMap['format'] is String ? matchLogsFromJson(jsonMap).last : null;
    record = log?.replay ?? ReplayRecord.fromJson(jsonMap);
  } on FormatException catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay payload: ${error.message}',
    );
    // ReplayRecord.fromJson may throw ArgumentError on invalid values.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay payload: ${error.message ?? error}',
    );
    // ReplayRecord.fromJson may throw StateError on missing required state.
    // ignore: avoid_catching_errors
  } on StateError catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay payload: ${error.message}',
    );
    // Malformed nested fields may throw TypeError during map decoding.
    // ignore: avoid_catching_errors
  } on TypeError catch (error) {
    return (
      record: null,
      log: null,
      error: 'Invalid replay field type: $error',
    );
  }
  return switch (replayToStep(catalog, record, record.actions.length)) {
    EngineErr(:final error) => (
      record: null,
      log: null,
      error:
          'Replay is incompatible with the active card catalog: '
          '${error.message}',
    ),
    EngineOk() => (record: record, log: log, error: null),
  };
}

Future<void> _openImportReplayDialog(
  BuildContext context,
  TableCubit cubit,
) async {
  final chosen = await showRealmDialog<(ReplayRecord, MatchRecord?)>(
    context: context,
    builder: (_) => _ImportReplayDialog(catalog: cubit.catalog),
  );
  if (chosen == null || !context.mounted) {
    return;
  }
  RealmToasts.of(context).clear();
  // A match that was copied on a device is one of its player, who is the first.
  final (record, log) = chosen;
  await (log == null
      ? cubit.loadReplay(record: record, viewer: .p1)
      : cubit.loadPlayedMatch(log));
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
    if (result.record case final record?) {
      Navigator.of(context).pop((record, result.log));
    } else {
      setState(() => _error = result.error);
    }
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

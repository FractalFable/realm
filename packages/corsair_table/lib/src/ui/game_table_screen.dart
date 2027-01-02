import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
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
import '../sound/sound_scope.dart';
import 'ability_labels.dart';
import 'action_log_sheet.dart';
import 'arrange_cards.dart';
import 'card_art.dart';
import 'card_buttons.dart';
import 'card_picker.dart';
import 'card_preview.dart';
import 'card_sort.dart';
import 'card_tile.dart';
import 'checkpoint_dialog.dart';
import 'coach.dart';
import 'deck_dialog.dart';
import 'energy_gauge.dart';
import 'energy_pool.dart';
import 'energy_row.dart';
import 'floating_window.dart';
import 'hand_fan.dart';
import 'log_text.dart';
import 'match_end_dialog.dart';
import 'open_hand.dart';
import 'pile_places.dart';
import 'playmat_plan.dart';
import 'reactions.dart';
import 'replay_flags.dart';
import 'screen/board_zones.dart';
import 'screen/hand_cards.dart';
import 'screen/match_questions.dart';
import 'screen/player_strip.dart';
import 'screen/playmat_columns.dart';
import 'screen/question_cards.dart';
import 'screen/replay_dock.dart';
import 'screen/side_rail.dart';
import 'screen/table_bars.dart';
import 'screen/table_clocks.dart';
import 'screen/table_edges.dart';
import 'screen/table_menu.dart';
import 'screen/table_messages.dart';
import 'screen/table_status.dart';
import 'table_effects.dart';
import 'table_treasures.dart';
import 'table_zones.dart';
import 'teacher.dart';
import 'whole_screen.dart';

part 'card_moves.dart';
part 'energy_holding.dart';
part 'prompt_panels.dart';
part 'table_shortcuts.dart';
part 'tap_choices.dart';
part 'watch_view.dart';

/// Dragging active Energy onto an own Leader or Character. How high up on the
/// card it is let go says how much of it the card gets.
final class const EnergyTokenDrag();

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
    this.onOpenMusic,
    this.exitLabel = 'Return to Lobby',
    this.treasures = const {},
    this.connectingMessage,
    super.key,
  });

  /// What it says until an online match is there, instead of its ID.
  final String? connectingMessage;

  /// Opens the settings of the app from the menu of the table, if there are any.
  final ValueChanged<BuildContext>? onOpenSettings;

  /// Opens the music of the app from there, if it can play any.
  final ValueChanged<BuildContext>? onOpenMusic;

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
        extraAction: NamedButton(
          name: 'corsair_import_replay_button',
          onPressed: () => unawaited(
            openImportReplayDialog(context, context.read<TableCubit>()),
          ),
          icon: RealmIcons.fileArrowUp,
          label: 'Import Replay JSON',
        ),
      ),
      TableConnecting(:final matchId) => _StatusPlaceholder(
        icon: RealmIcons.refresh,
        title: 'Connecting to Match',
        message:
            connectingMessage ??
            (matchId == null
                ? 'Establishing match connection...'
                : 'Joining match $matchId...'),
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
          bottomSeat: active.bottomSeat,
          bottomLeader: active.bottomBoard.leader.cardId,
          topLeader: active.topBoard.leader.cardId,
          ownSeat: active.ownSeat,
          looks: active.looks,
          pictures: active.lookPictures,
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
              onOpenMusic: onOpenMusic,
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
    this.onOpenMusic,
  });

  final TableActive active;
  final ReplayReviewBuilder? reviewBuilder;
  final ValueChanged<BuildContext>? onOpenSettings;
  final ValueChanged<BuildContext>? onOpenMusic;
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
    with
        _EnergyHolding,
        _TapChoices,
        _WatchView,
        _CardMoves,
        _PromptPanels,
        _TableShortcuts {
  int? _lastPromptSequence;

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

  /// What the coach says now, if the player has one at this table.
  late CoachState _coach;

  /// Turns the coach on or off. `null` where there can be none.
  VoidCallback? _toggleCoach;

  /// Whether the coach is a teacher, and what it explains now.
  bool _isLesson = false;
  TeacherMoment? _moment;

  bool get _isCoached => _toggleCoach != null && _coach is! CoachOff;

  /// The cards that the first idea of the coach is about.
  @override
  Set<String> get _ideaCards => _isCoached
      ? _coach.adviceFor(widget.active)?.best.cards ?? const {}
      : const {};

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final coach = context.watch<CoachCubit>();
    _coach = coach.state;
    _isLesson = coach.lesson != null;
    _moment = context.watch<TeacherCubit>().state;
    _toggleCoach = coach.canCoach(widget.active) ? coach.toggle : null;
    return CallbackShortcuts(
      bindings: _shortcuts,
      child: Focus(
        autofocus: true,
        child: TableSounds(
          active: widget.active,
          child: TableEffects(
            active: widget.active,
            catalog: widget.catalog,
            drag: _drag,
            onDraw: () => SoundScope.play(context, .draw),
            onShowing: cubit.tableShows,
            onShowsTurnStarts: (shows) => cubit.showsTurnStarts = shows,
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
  bool _hasEdges(Size page) => _isForPlayer(page) && _planOf(page) == null;

  /// Whether the page is one for somebody who plays, and not for reading.
  bool _isForPlayer(Size page) =>
      TableMetrics.hasRoomyRail(page) &&
      isSeated(widget.active) &&
      TableEdges.fits(_textScale);

  double get _textScale => MediaQuery.textScalerOf(context).scale(10) / 10;

  /// Where everything is if the player wants two playmats and the page has room
  /// for them, below the line of the coach too, or else `null`.
  @override
  PlaymatPlan? _planOf(Size page) =>
      LookScope.of(context).layout == .playmats && _isForPlayer(page)
      ? PlaymatPlan.fit(
          page,
          textScale: _textScale,
          places: TableMetrics.placesFor(
            allowed: widget.catalog.rules.maxCharacters,
          ),
          above: _isCoached ? _coachLineHeight(page) + 4 : 0,
        )
      : null;

  /// How high the line of the coach or the teacher is above the table.
  double _coachLineHeight(Size page) => _isLesson
      ? TeacherLine.heightFor(_textScale, isLow: page.height < 500)
      : CoachLine.heightFor(_textScale);

  static const _reviewWidth = 320.0;

  /// How much of the page on the right is not for the table.
  @override
  double _widthBesidesTable(Size page) {
    if (!TableMetrics.hasRail(page)) return 0;
    if (_onlyCards) return _WatchEdge.columnWidth;
    if (_planOf(page) case final plan?) return plan.right;
    // Nothing else may be here that opens and closes during a match: the cards
    // would change their size and place each time.
    final hasColumn = _hasRoomBeside(page) && _review(isCompact: false) != null;
    return (_hasEdges(page) ? 0 : SideRail.widthFor(page.width)) +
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
      steps: energyStepsFor(active, widget.catalog, found.$2),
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
    // With two playmats, the log is always open beside them.
    final plan = _planOf(page);
    final hasMats = plan != null;
    final floatsLog = _actionLogFloats && hasRoomBeside && !hasMats;
    final icons = TableIcons(
      active: active,
      catalog: catalog,
      onToggleActionLog: hasMats ? null : () => unawaited(_toggleActionLog()),
      handSort: _handSort,
      onSortHand: hasRail ? null : _sortHand,
      onOpenSettings: widget.onOpenSettings,
      onOpenMusic: widget.onOpenMusic,
      // Where there is room beside the table, they are in sight.
      onOpenTreasures: isRoomy ? null : onOpenTreasures,
      hasShortcuts: hasRail,
      hasMarkButton:
          hasEdges || hasMats || hasRail && SideRail.hasRoomToMark(page.width),
      onToggleCoach: _toggleCoach,
      isCoached: _isCoached,
      isLesson: _isLesson,
      hasCoachButton: hasEdges || hasMats,
      // A replay has it beside its other controls.
      onWatchView: active.mode == .replay || isSeated(active)
          ? null
          : _toggleWatchView,
    );
    final lineHeight = _isLesson && hasEdges
        ? TeacherLine.heightBetweenBoards
        : _coachLineHeight(page);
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
                    : TopBar.height + BottomBar.heightFor(textScale)) -
                coachHeight,
          );
    final edge = hasEdges ? TableEdges.widthFor(page.width) : 0.0;
    // What is not for the cards in play, before and behind them.
    final before = plan?.left ?? edge;
    final besides = before + edge;
    final metrics = plan != null
        ? TableMetrics.onMats(plan)
        : TableMetrics.fit(
            hasEdges
                ? Size(
                    room.width - besides,
                    room.height - TableEdges.bandHeight,
                  )
                : room,
            textScale: textScale,
            isPhone: !hasRail,
            places: TableMetrics.placesFor(
              allowed: catalog.rules.maxCharacters,
            ),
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
        : answersOnCard(active, cardButtons, catalog);
    // Between the boards, a question covers no card.
    final isOnLine =
        hasEdges &&
        switch (askedOf(active)) {
          ConfirmAbilityPrompt(others: []) => true,
          ChooseOptionPrompt(spots: _?) => true,
          ChooseOptionPrompt(:final labels) => TableEdges.fitsOnLine(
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
    final status = statusOf(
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
      // Beside two mats, that button is always there.
      onTakeAll: hasMats ? null : _onTakeAll,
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
      pool: plan == null ? null : _energyPool(page),
      beside: plan == null
          ? null
          : (hand) => PlaymatHandColumn(
              active: active,
              catalog: catalog,
              hand: hand,
              handSort: _handSort,
              onSortHand: _sortHand,
              treasures: widget.treasures,
              onOpenTreasures: onOpenTreasures,
              width: plan.left,
              onBack: widget.onBack,
              nowMs: widget.nowMs,
            ),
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
      final panelSide = (space.width - panelSize.width) / 2;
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
                        child: TableEdges(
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
                          band: TableEdges.bandHeight,
                          coach: panel == null ? coachLine : null,
                          coachHeight: lineHeight,
                          onBack: widget.onBack,
                          nowMs: widget.nowMs,
                        ),
                      ),
                    if (isArrowAbove) arrow,
                    if (panel != null)
                      Positioned(
                        left: before + panelSide,
                        right: edge + panelSide,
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
                    ?flagNoteOnTable(active),
                    if (floatsLog) Positioned.fill(child: _logWindow(edge)),
                  ],
                ),
              ),
            ),
            if (review != null) SizedBox(width: _reviewWidth, child: review),
            if (plan != null)
              SizedBox(
                width: plan.right,
                child: PlaymatLogColumn(
                  active: active,
                  catalog: catalog,
                  status: status,
                  icons: icons,
                  log: _log(isNarrow: true),
                  onPlay: _play,
                  hasPool: _usesPool,
                  onTakeAll: _onTakeAll,
                  hasCardButtons: cardButtons != null,
                  nowMs: widget.nowMs,
                ),
              )
            else if (!hasEdges)
              SizedBox(
                width: SideRail.widthFor(page.width),
                child: SideRail(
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
        BottomBar.heightFor(textScale) +
        (active.bottomBoard.visibleHand == null
            ? 0
            : metrics.handCardHeight + 8);
    return CardPreviewHost(
      isEnabled: _canPreview,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          TopBar(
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
                    BottomBar(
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
                    flagNoteOn(active) != null)
                  Positioned.fill(
                    key: const ValueKey('corsair_table_notes'),
                    bottom: notesEnd,
                    child: AboveTableEffects(
                      child: TableNotes(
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
        Positioned.fill(child: TableNotes(active: active, isAtTop: true)),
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
      child: _log(
        titleBuilder: handle,
        onClose: () => setState(() => _actionLogFloats = false),
      ),
    ),
  );

  Widget _log({
    Widget Function(Widget title)? titleBuilder,
    VoidCallback? onClose,
    bool isNarrow = false,
  }) => ActionLogSheet(
    entries: widget.active.projectedState.log,
    p1Handle: widget.active.p1Handle,
    p2Handle: widget.active.p2Handle,
    viewerSeat: widget.active.ownSeat,
    words: widget.catalog.words,
    cards: LogCards(
      catalog: widget.catalog,
      match: widget.active.projectedState,
    ),
    storage: widget.storage,
    titleBuilder: titleBuilder,
    onClose: onClose,
    isNarrow: isNarrow,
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

  /// Both boards and the hand, and nothing else. With [beside], the hand goes
  /// into that column on the left, and [pool] onto the own playmat.
  Widget _buildTable({
    required TableMetrics pageMetrics,
    required bool hasCardButtons,
    required Set<String> answersOn,
    required bool isCompact,
    required bool hasTray,
    required double edge,
    required Widget? review,
    required Widget? pool,
    required Widget Function(Widget? hand)? beside,
  }) {
    final active = widget.active;
    final catalog = widget.catalog;
    final isReplay = active.mode == .replay;
    BoardZoneSection board({
      required TableMetrics metrics,
      required bool isBottom,
    }) => BoardZoneSection(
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
      pool: isBottom ? pool : null,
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
              child: ReplayDock(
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
            child: HandCards(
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
    final plan = pageMetrics.plan;
    final table = Flex(
      direction: beside == null ? .vertical : .horizontal,
      crossAxisAlignment: .stretch,
      children: [
        if (beside != null) SizedBox(width: plan?.left, child: beside(hand)),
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
                      (edge > 0 ? TableEdges.bandHeight / 2 : 0),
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
                                  child: Padding(
                                    padding: EdgeInsets.all(
                                      plan?.mat.left ?? 0,
                                    ),
                                    child: BoardGround(
                                      isFramed: plan != null,
                                      key: ValueKey(
                                        'corsair_ground_${seat.name}',
                                      ),
                                      isBottom: seat == active.bottomSeat,
                                      hasTurn:
                                          active.projectedState.activePlayer ==
                                          seat,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // On the ground and below the cards, which keep their
                        // colors.
                        Positioned.fill(
                          child: ClipPath(
                            clipper: plan == null ? null : PlaymatClipper(plan),
                            clipBehavior: plan == null ? .none : .antiAlias,
                            child: PriorityMark(
                              seat: active.actingSeat,
                              bottomSeat: active.bottomSeat,
                              top: top,
                              boardHeight: height,
                              edge: edge,
                            ),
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
        if (beside == null) ?hand,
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
    if (plan != null) {
      return ColoredBox(color: context.colors.ground, child: page);
    }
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
              child: SelectionTray(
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
}

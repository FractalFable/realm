import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import 'ability_labels.dart';
import 'action_log_sheet.dart';
import 'arrange_cards.dart';
import 'card_art.dart';
import 'card_picker.dart';
import 'card_preview.dart';
import 'card_tile.dart';
import 'reactions.dart';
import 'report_problem_dialog.dart';
import 'table_dialogs.dart';
import 'table_effects.dart';
import 'table_zones.dart';

/// Drag payload for playmat drag-and-drop gestures.
sealed class TableDragPayload {
  const TableDragPayload();
}

/// Dragging a playable hand card onto the player's own board to play it.
final class const HandCardDrag({
  required final String instanceId,
  required final CardType type,
}) extends TableDragPayload;

/// Dragging an active Energy token onto an own Leader or Character to attach.
final class const EnergyTokenDrag() extends TableDragPayload;

/// Dragging a ready attacker onto a card of the opponent that it may attack.
final class const AttackerCardDrag(final String instanceId)
    extends TableDragPayload;

TableLegalHints _resolveHints(TableActive active, CardCatalog catalog) =>
    active.legalHints ??
    TableLegalHints.fromProjectedState(active.projectedState, catalog);

/// What an attack may aim at, in words.
String _attackTargetsLabel(GameRules rules) {
  final words = rules.words;
  final targets = rules.attackTargets;
  final character = switch ((
    targets.contains(AttackTarget.restedCharacters),
    targets.contains(AttackTarget.activeCharacters),
  )) {
    (true, true) => 'a rested or ready ${words.character}',
    (true, false) => 'a rested ${words.character}',
    (false, true) => 'a ready ${words.character}',
    (false, false) => null,
  };
  return [
    if (targets.contains(AttackTarget.leader)) 'opponent ${words.leader}',
    ?character,
  ].join(' or ');
}

/// What the viewer can do in the phase that their turn is in.
String _phaseHint(TableActive active, CardCatalog catalog) {
  final phase = active.projectedState.turnPhase(catalog.rules);
  final actions = phase?.actions ?? const {};
  final choices = [
    if (actions.contains(RulesAction.play)) 'tap a hand card to play',
    if (actions.contains(RulesAction.attach)) 'attach ${catalog.words.energy}',
    if (actions.contains(RulesAction.attack))
      'tap a ready card to attack'
    // Where cards attack, the same tap also shows their abilities.
    else if (actions.contains(RulesAction.activate))
      'tap a card in play to use its ability',
  ];
  final name = 'Your ${phase?.name ?? 'Main'} Phase';
  if (choices.isEmpty) return '$name.';
  final last = choices.removeLast();
  final list = switch (choices.length) {
    0 => last,
    1 => '${choices.single}, or $last',
    _ => '${choices.join(', ')}, or $last',
  };
  return '$name — $list.';
}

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

String _selectedBoardHint(TableActive active, CardCatalog catalog) {
  final targets = _attackTargetsLabel(catalog.rules);
  final selectedId = active.selectedAttackerInstanceId;
  if (selectedId == null) {
    return 'Tap $targets to declare attack.';
  }
  final projected = active.projectedState;
  final found = projected.findInPlay(selectedId);
  if (found == null) {
    return 'Tap $targets to declare attack.';
  }
  final (owner, card) = found;
  final def = catalog.require(card.cardId);
  if (def.type == .stage) return _stageHint(active, catalog, card, def);
  final power = projected.effectivePower(owner, card, catalog);
  final canAttack = _resolveHints(
    active,
    catalog,
  ).attackTargetsByAttacker.containsKey(selectedId);
  if (canAttack) {
    return 'Attack with ${def.nameWithId}, $power power — tap $targets.';
  }
  final hasMainAbility =
      owner == active.bottomSeat &&
      active.allows(.activate, catalog) &&
      def.abilitiesFor(.activateMain).isNotEmpty;
  if (hasMainAbility) {
    return '${def.nameWithId}, $power power, selected — cannot attack right now; '
        'use Activate or Inspect below.';
  }
  return '${def.nameWithId}, $power power, selected — cannot attack right now.';
}

/// What a chosen Stage can do, or why it can do nothing.
String _stageHint(
  TableActive active,
  CardCatalog catalog,
  CardInstance card,
  CardDefinition def,
) {
  final abilities = def.abilitiesFor(.activateMain);
  if (abilities.isEmpty) return '${def.nameWithId} has no ability to activate.';
  if (!active.allows(.activate, catalog)) {
    return '${def.nameWithId} selected — abilities cannot be used in this phase.';
  }
  final engine = GameEngine(catalog);
  final view = active.projectedState;
  final seat = active.bottomSeat;
  String? problem;
  for (final ability in abilities) {
    final refusal = engine.whyNotActivate(view, seat, card, ability);
    final reason = refusal == null
        ? wastedReason(ability, view, seat, card, catalog)
        : 'Cannot be used now: '
              '${refusal.message.replaceAll('Energy', catalog.words.energy)}';
    if (reason == null) {
      return '${def.nameWithId} selected — use its ability below.';
    }
    problem ??= reason;
  }
  return '${def.nameWithId} — $problem';
}

Widget _draggableCard({
  required TableDragPayload data,
  required CardDefinition definition,
  required GameWords words,
  required CardInstance instance,
  required double width,
  required Widget child,
  bool inPlay = false,
  int? effectivePower,
  int? effectiveCost,
  Set<CardKeyword> grantedKeywords = const {},
}) => Draggable<TableDragPayload>(
  data: data,
  // A swipe along the hand scrolls it, and one up plays the card.
  affinity: data is HandCardDrag ? .vertical : null,
  feedback: Opacity(
    opacity: 0.85,
    child: BoardCardTile(
      definition: definition,
      words: words,
      instance: instance,
      effectivePower: effectivePower,
      effectiveCost: effectiveCost,
      grantedKeywords: grantedKeywords,
      width: width,
      inPlay: inPlay,
      selected: true,
    ),
  ),
  childWhenDragging: Opacity(
    opacity: 0.35,
    child: BoardCardTile(
      definition: definition,
      words: words,
      instance: instance,
      effectivePower: effectivePower,
      effectiveCost: effectiveCost,
      grantedKeywords: grantedKeywords,
      width: width,
      inPlay: inPlay,
    ),
  ),
  child: child,
);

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
    super.key,
  });

  /// Draws the artwork of a card, for an app that has some.
  final CardArtBuilder? cardArtBuilder;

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
          nowMs: nowMs,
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
    this.onBack,
    this.nowMs,
  });

  final TableActive active;
  final CardCatalog catalog;
  final VoidCallback? onBack;
  final int Function()? nowMs;

  @override
  State<_ActivePlaymat> createState() => _ActivePlaymatState();
}

class _ActivePlaymatState extends State<_ActivePlaymat> {
  final List<String> _pendingMultiTargets = [];
  int? _lastPromptSequence;

  /// The card of the hand that waits until a Character has made room for it.
  String? _roomFor;
  bool _actionLogOpen = false;

  /// Whether the log is beside the table, where there is room for that.
  bool _actionLogDocked = false;

  /// From this size on, the log goes beside the table instead of above it.
  static const _dockedLogMinSize = Size(1180, 560);
  static const _dockedLogWidth = 320.0;

  @override
  void didUpdateWidget(covariant _ActivePlaymat oldWidget) {
    super.didUpdateWidget(oldWidget);
    final seq = widget.active.projectedState.sequence;
    if (_lastPromptSequence != seq) {
      _lastPromptSequence = seq;
      _pendingMultiTargets.clear();
      _roomFor = null;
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
  }

  /// Plays [card] of the hand. On a full board, the player first taps the
  /// Character that makes room. Where the rules allow no more, the engine says
  /// why it cannot be played.
  void _play(String card) {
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
      return;
    }
    unawaited(
      context.read<TableCubit>().submitAction(
        active.isViewerDefending
            ? PlayCounterCardAction(handInstanceId: card)
            : PlayCardAction(handInstanceId: card),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _onSpaceShortcut,
        const SingleActivator(LogicalKeyboardKey.keyE): _onEnergyShortcut,
        const SingleActivator(LogicalKeyboardKey.keyL): _onActionLogShortcut,
        const SingleActivator(LogicalKeyboardKey.escape): _onEscapeShortcut,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _onReplayStepShortcut(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _onReplayStepShortcut(1),
        const SingleActivator(LogicalKeyboardKey.keyP):
            _onReplayPlayPauseShortcut,
      },
      child: Focus(
        autofocus: true,
        child: TableEffects(
          active: widget.active,
          catalog: widget.catalog,
          child: _buildScaffold(context),
        ),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final active = widget.active;
    final catalog = widget.catalog;
    return RealmPage(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, page) {
            final table = _buildTable(context);
            final docks = _canDockLog(page.biggest);
            return Row(
              crossAxisAlignment: .stretch,
              children: [
                Expanded(child: table),
                if (docks && _actionLogDocked)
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
                          onClose: () =>
                              setState(() => _actionLogDocked = false),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  static bool _canDockLog(Size page) =>
      page.width >= _dockedLogMinSize.width &&
      page.height >= _dockedLogMinSize.height;

  Widget _buildTable(BuildContext context) {
    final active = widget.active;
    final catalog = widget.catalog;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final metrics = TableMetrics.fit(
          constraints.biggest,
          textScale: MediaQuery.textScalerOf(context).scale(10) / 10,
          places: TableMetrics.placesFor(allowed: catalog.rules.maxCharacters),
        );
        final boards = [
          _BoardZoneSection(
            active: active,
            board: active.topBoard,
            handle: active.topHandle,
            catalog: catalog,
            compact: isCompact,
            metrics: metrics,
            isBottom: false,
            pendingMultiTargets: _pendingMultiTargets,
            isMakingRoom: _roomFor != null,
            onPlay: _play,
            onBoardTap: _handleBoardCardTap,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 6,
              children: [
                _CenterBattlefieldBanner(
                  active: active,
                  catalog: catalog,
                  compact: isCompact,
                  pendingMultiTargets: _pendingMultiTargets,
                  onConfirmMultiTargets: _confirmMultiTargets,
                  onCancelRoom: _roomFor == null
                      ? null
                      : () => setState(() => _roomFor = null),
                ),
                if (active.projectedState.pendingTriggers.isNotEmpty)
                  _PendingTriggerQueueTray(
                    active: active,
                    catalog: catalog,
                    compact: isCompact,
                  ),
              ],
            ),
          ),
          _BoardZoneSection(
            active: active,
            board: active.bottomBoard,
            handle: active.bottomHandle,
            catalog: catalog,
            compact: isCompact,
            metrics: metrics,
            isBottom: true,
            pendingMultiTargets: _pendingMultiTargets,
            isMakingRoom: _roomFor != null,
            onPlay: _play,
            onBoardTap: _handleBoardCardTap,
          ),
        ];
        final panel = _panel();
        final table = Column(
          crossAxisAlignment: .stretch,
          children: [
            _TopBar(
              active: active,
              catalog: catalog,
              compact: isCompact,
              onBack: widget.onBack,
              nowMs: widget.nowMs,
              onToggleActionLog: () => unawaited(_toggleActionLog()),
            ),
            if (isCompact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _PlayerLine(
                  active: active,
                  board: active.topBoard,
                  handle: active.topHandle,
                  words: catalog.words,
                  compact: true,
                ),
              ),
            if (active.reconnecting) const _ReconnectingBanner(),
            if (active.errorBanner case final banner?)
              _ErrorBanner(
                message: banner,
                onDismiss: context.read<TableCubit>().clearErrorBanner,
              ),
            Expanded(
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, box) => SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: box.maxHeight,
                              ),
                              child: Column(
                                crossAxisAlignment: .stretch,
                                mainAxisAlignment: .spaceBetween,
                                children: boards,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Without a hand to show, nothing else names this player.
                      if (active.mode == .replay ||
                          active.bottomBoard.visibleHand == null)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: _PlayerLine(
                            active: active,
                            board: active.bottomBoard,
                            handle: active.bottomHandle,
                            words: catalog.words,
                            compact: isCompact,
                          ),
                        ),
                      if (active.mode == .replay)
                        // On a phone on its side, half of the room is for the table.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height / 2,
                          ),
                          child: SingleChildScrollView(
                            child: _ReplayDock(
                              active: active,
                              catalog: catalog,
                              compact: isCompact,
                            ),
                          ),
                        )
                      else
                        _PlayerHandAndControlsDock(
                          active: active,
                          catalog: catalog,
                          compact: isCompact,
                          metrics: metrics,
                          pendingMultiTargets: _pendingMultiTargets,
                          waiting: _roomFor,
                          onPlay: _play,
                          onPick: _handleBoardCardTap,
                        ),
                    ],
                  ),
                  if (panel != null) Positioned.fill(child: panel),
                ],
              ),
            ),
          ],
        );
        final hasHandCard = active.selectedHandInstanceId != null;
        // The size that counts below is that of the table.
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(size: constraints.biggest),
          child: CardPreviewHost(
            child: !isCompact && !TableMetrics.isShort(constraints.maxHeight)
                ? table
                : Stack(
                    children: [
                      table,
                      // A card of the hand has no target on the board, so its
                      // text is over the board below. The buttons for a card
                      // on the board are over the hand, away from all targets.
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom:
                            (isCompact ? 60 : 8) +
                            (hasHandCard ? metrics.handCardHeight + 8 : 0),
                        child: Align(
                          // The buttons of a wide table are on the right.
                          alignment: isCompact || hasHandCard
                              ? .bottomRight
                              : .bottomCenter,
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
                  ),
          ),
        );
      },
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

  void _onEscapeShortcut() {
    if (_isTextInputFocused()) return;
    if (_roomFor != null) setState(() => _roomFor = null);
    context.read<TableCubit>().clearSelection();
  }

  void _onReplayStepShortcut(int delta) {
    if (_isTextInputFocused() || widget.active.mode != .replay) return;
    context.read<TableCubit>().stepReplay(delta);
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

  /// The cards that the match asks about and that are not on the table.
  Widget? _panel() {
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
          title: targetTitle(pendingEffect, words: words),
          catalog: catalog,
          cards: {
            for (final id in candidateInstanceIds)
              id: _cardIn(active.projectedState, id),
          },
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
      LifeTriggerPrompt(:final lifeCard) => _LifeTriggerPanel(
        key: key,
        lifeCard: lifeCard,
        catalog: catalog,
      ),
      _ => null,
    };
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
    if (_askedOf(active)
        case SelectTargetsPrompt(:final candidateInstanceIds, :final maxTargets)
        when maxTargets > 1) {
      // The picker has them all, and keeps what is chosen.
      if (!_areOnTable(active, candidateInstanceIds)) return;
      if (candidateInstanceIds.contains(instanceId)) {
        _toggleMultiTarget(instanceId, maxTargets);
      }
      return;
    }
    unawaited(cubit.tapBoardTarget(instanceId));
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.active,
    required this.catalog,
    required this.compact,
    required this.onToggleActionLog,
    this.onBack,
    this.nowMs,
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;
  final VoidCallback onToggleActionLog;
  final VoidCallback? onBack;
  final int Function()? nowMs;

  static void _onReport(BuildContext context) => unawaited(
    showReportProblemDialog(context, cubit: context.read<TableCubit>()),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final projected = active.projectedState;
    final activeHandle = active.handleOf(projected.activePlayer);
    final phaseLabel = _phaseLabel(projected, catalog);
    final isOnline = active.mode == .online;
    final statusLabel = switch (active.mode) {
      .soloBot => 'Solo Bot',
      .goldfish => 'Goldfish',
      .replay => 'Replay',
      .online => active.opponentConnected ? 'Online' : 'Opponent Offline',
    };
    final statusColor = isOnline && !active.opponentConnected
        ? colors.dangerSoft
        : colors.leafSoft;
    final statusForeground = isOnline && !active.opponentConnected
        ? colors.onDangerSoft
        : colors.onLeafSoft;
    final offlineDeadline = isOnline && !active.opponentConnected
        ? active.opponentReconnectDeadlineMs
        : null;

    final backBtn = onBack == null
        ? null
        : Semantics(
            identifier: 'corsair_back',
            child: RealmIconButton(
              key: const ValueKey('corsair_back'),
              tooltip: 'Back',
              icon: const Icon(RealmIcons.arrowLeft),
              onPressed: onBack,
            ),
          );
    final badges = [
      if (!projected.isGameOver)
        TurnMarker(
          handle: activeHandle,
          mine: projected.viewer.seat == projected.activePlayer,
        ),
      _HeaderBadge(
        label: 'Turn ${projected.turnNumber}',
        background: colors.brandSoft,
        foreground: colors.onBrandSoft,
      ),
      _HeaderBadge(
        label: phaseLabel,
        background: colors.emberSoft,
        foreground: colors.onEmberSoft,
      ),
      if (offlineDeadline != null)
        _OpponentOfflineChip(
          deadlineMs: offlineDeadline,
          nowMs: nowMs,
          background: statusColor,
          foreground: statusForeground,
        )
      else
        _HeaderBadge(
          label: statusLabel,
          background: statusColor,
          foreground: statusForeground,
        ),
    ];
    final actions = <Widget>[
      if (active.hasReactions)
        ReactionButton(
          onSelected: active.reconnecting || active.emoteCoolingDown
              ? null
              : (emote) =>
                    unawaited(context.read<TableCubit>().sendEmote(emote)),
        ),
      if (isOnline && !compact)
        Semantics(
          identifier: 'corsair_mute_emotes_button',
          child: RealmIconButton(
            key: const ValueKey('corsair_mute_emotes_button'),
            tooltip: active.emotesMuted ? 'Show reactions' : 'Hide reactions',
            icon: Icon(
              active.emotesMuted
                  ? RealmIcons.chatSlash
                  : RealmIcons.chatTeardrop,
            ),
            onPressed: context.read<TableCubit>().toggleMuteEmotes,
          ),
        ),
      if (!compact && active.mode != .replay)
        Semantics(
          identifier: 'corsair_report_problem',
          child: RealmIconButton(
            key: const ValueKey('corsair_report_problem'),
            tooltip: 'Report a problem',
            icon: const Icon(RealmIcons.warningCircle),
            onPressed: () => _onReport(context),
          ),
        ),
      if (!compact)
        Semantics(
          identifier: 'corsair_shortcuts_help',
          child: RealmIconButton(
            key: const ValueKey('corsair_shortcuts_help'),
            tooltip: 'Keyboard shortcuts',
            icon: const Icon(RealmIcons.keyboard),
            onPressed: () =>
                unawaited(showShortcutsHelpDialog(context, catalog: catalog)),
          ),
        ),
      Semantics(
        identifier: 'corsair_combat_log',
        child: RealmIconButton(
          key: const ValueKey('corsair_combat_log'),
          tooltip: 'Action Log',
          icon: const Icon(RealmIcons.receipt),
          onPressed: onToggleActionLog,
        ),
      ),
      // What is rarely needed waits in a menu where there is little room.
      if (compact && active.mode != .replay)
        Semantics(
          identifier: 'corsair_table_menu',
          child: RealmMenuButton<VoidCallback>(
            key: const ValueKey('corsair_table_menu'),
            tooltip: 'More',
            onSelected: (run) => run(),
            options: [
              if (isOnline)
                RealmOption(
                  key: const ValueKey('corsair_mute_emotes_button'),
                  identifier: 'corsair_mute_emotes_button',
                  value: context.read<TableCubit>().toggleMuteEmotes,
                  child: Text(
                    active.emotesMuted ? 'Show reactions' : 'Hide reactions',
                  ),
                ),
              RealmOption(
                key: const ValueKey('corsair_report_problem'),
                identifier: 'corsair_report_problem',
                value: () => _onReport(context),
                child: const Text('Report a problem'),
              ),
              if (active.isPlaying)
                RealmOption(
                  key: const ValueKey('corsair_concede'),
                  identifier: 'corsair_concede',
                  value: () => unawaited(_onConcede(context)),
                  child: const Text('Concede'),
                ),
            ],
          ),
        )
      else if (active.isPlaying)
        Semantics(
          identifier: 'corsair_concede',
          child: RealmIconButton(
            key: const ValueKey('corsair_concede'),
            tooltip: 'Concede',
            icon: const Icon(RealmIcons.flagPennant),
            onPressed: () => _onConcede(context),
          ),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          ?backBtn,
          Expanded(
            flex: 3,
            child: Align(
              alignment: .centerLeft,
              child: FittedBox(
                fit: .scaleDown,
                child: Row(spacing: 6, children: badges),
              ),
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: _PlayerLine(
                active: active,
                board: active.topBoard,
                handle: active.topHandle,
                words: catalog.words,
                compact: false,
              ),
            ),
          ],
          ...actions,
        ],
      ),
    );
  }

  Future<void> _onConcede(BuildContext context) async {
    final cubit = context.read<TableCubit>();
    if (await confirmConcedeDialog(context)) {
      await cubit.concede();
    }
  }

  static String _phaseLabel(ProjectedGameState state, CardCatalog catalog) {
    final GameRules(:turn, :attack) = catalog.rules;
    if (state.battle case final battle?) {
      String nameOf(RulesAction action, String otherwise) =>
          attack.phases.values
              .where((phase) => phase.actions.contains(action))
              .firstOrNull
              ?.name ??
          otherwise;
      return switch (battle.step) {
        .attack => 'Battle: Attack',
        .block => 'Battle: ${nameOf(.block, 'Block')}',
        .counter => 'Battle: ${nameOf(.counter, catalog.words.counter)}',
        .damage => 'Battle: Damage',
      };
    }
    if (state.isGameOver) return 'Game Over';
    // The built-in game calls the phase what the pack calls Energy.
    if (turn != GameRules.builtIn.turn || state.phase == .main) {
      if (state.turnPhase(catalog.rules) case final phase?) return phase.name;
    }
    return switch (state.phase) {
      .chooseTurnOrder => 'Turn Order',
      .mulligan => 'Mulligan',
      .refresh => 'Refresh',
      .draw => 'Draw',
      .energy => catalog.words.energy,
      .main => 'Main',
      .end => 'End',
      .gameOver => 'Game Over',
    };
  }
}

class _OpponentOfflineChip extends StatefulWidget {
  const _OpponentOfflineChip({
    required this.deadlineMs,
    required this.background,
    required this.foreground,
    this.nowMs,
  });

  final int deadlineMs;
  final int Function()? nowMs;
  final Color background;
  final Color foreground;

  @override
  State<_OpponentOfflineChip> createState() => _OpponentOfflineChipState();
}

class _OpponentOfflineChipState extends State<_OpponentOfflineChip> {
  Timer? _timer;
  late int _remaining;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _OpponentOfflineChip oldWidget) {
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
  Widget build(BuildContext context) => _HeaderBadge(
    key: const ValueKey('corsair_opponent_offline_chip'),
    label: 'Opponent offline · ${_remaining}s',
    background: widget.background,
    foreground: widget.foreground,
  );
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
            Text(
              'Reconnecting…',
              style: context.texts.small.copyWith(color: fg, fontWeight: .w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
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
              child: Text(
                message,
                style: context.texts.small.copyWith(color: colors.onDangerSoft),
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
    required this.isBottom,
    required this.pendingMultiTargets,
    required this.isMakingRoom,
    required this.onPlay,
    required this.onBoardTap,
  });

  final TableActive active;
  final ProjectedPlayerBoard board;
  final String handle;
  final CardCatalog catalog;
  final bool compact;
  final TableMetrics metrics;
  final bool isBottom;
  final List<String> pendingMultiTargets;

  /// Whether one of the player's Characters has to make room for another one.
  final bool isMakingRoom;

  /// Plays a card of the hand.
  final ValueChanged<String> onPlay;
  final ValueChanged<String> onBoardTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final projected = active.projectedState;
    final words = catalog.words;
    final isActiveSeat = projected.activePlayer == board.seat;

    final TableMetrics(:stacked, :gap, :sideWidth, :cardHeight) = metrics;
    final seat = board.seat;
    final life = EffectAnchor(
      place: .life(seat),
      child: _LifeColumn(
        life: board.life,
        catalog: catalog,
        width: sideWidth,
        height: cardHeight,
        onInspectFaceUp: (def) => unawaited(
          showCardInspectorDialog(context, definition: def, words: words),
        ),
      ),
    );
    final pileHeight = stacked ? cardHeight : (cardHeight - gap) / 2;
    final piles = [
      EffectAnchor(
        place: .deck(seat),
        child: CardPile(
          label: 'Deck',
          count: board.deckCount,
          width: sideWidth,
          height: pileHeight,
        ),
      ),
      EffectAnchor(
        place: .trash(seat),
        child: CardPile(
          key: ValueKey('corsair_trash_${board.seat.name}'),
          label: words.trash,
          count: board.trash.length,
          width: sideWidth,
          height: pileHeight,
          top: catalog[board.trash.lastOrNull?.cardId ?? ''],
          onPressed: () => unawaited(
            showTrashViewerDialog(
              context,
              title: '$handle ${words.trash}',
              cards: board.trash,
              catalog: catalog,
              artBuilder: CardArtScope.maybeOf(context),
            ),
          ),
        ),
      ),
    ];
    Widget place(
      CardInstance? card,
      String name,
      String label,
      IconData icon,
    ) => _ZoneSlotSwitcher(
      child: card == null
          ? EmptySlot(
              key: ValueKey('zone_empty_$name'),
              label: label,
              icon: icon,
              metrics: metrics,
            )
          : KeyedSubtree(
              key: ValueKey('zone_${name.split('_').first}_${card.instanceId}'),
              child: _buildPlayCardTile(context, card),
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
              ...characters,
              Column(spacing: gap, children: piles),
            ],
          ];
    // Fills the board, and scrolls only where that is not possible.
    final boardRows = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: .horizontal,
        child: Column(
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
    );

    // The half of whoever has the turn is lit up.
    final zoneBox = AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 12,
        vertical: gap,
      ),
      decoration: BoxDecoration(
        color: isActiveSeat
            ? Color.lerp(colors.ground, colors.brandSoft, 0.5)
            : colors.sunken,
        border: Border.symmetric(
          horizontal: BorderSide(
            color: isActiveSeat ? colors.brand : colors.line,
          ),
        ),
      ),
      child: boardRows,
    );
    Widget withReaction(Widget child) => ReactionBubbleArea(
      seat: seat,
      handle: handle,
      reaction: active.emotes[seat],
      isBottom: isBottom,
      child: child,
    );
    if (!isBottom || !active.allows(.play, catalog)) {
      return withReaction(zoneBox);
    }
    return withReaction(
      DragTarget<TableDragPayload>(
        key: const ValueKey('corsair_own_board_drop_zone'),
        onWillAcceptWithDetails: (d) => d.data is HandCardDrag,
        onAcceptWithDetails: (d) {
          final payload = d.data;
          if (payload is HandCardDrag) {
            onPlay(payload.instanceId);
          }
        },
        builder: (_, candidate, _) => candidate.isEmpty
            ? zoneBox
            : DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.ember, width: 2.5),
                ),
                child: zoneBox,
              ),
      ),
    );
  }

  Widget _buildPlayCardTile(BuildContext context, CardInstance card) {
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
        pendingMultiTargets.contains(card.instanceId);
    final isHighlighted = _isCardHighlighted(card, hints);
    final canActivate =
        isBottom &&
        active.allows(.activate, catalog) &&
        def
            .abilitiesFor(.activateMain)
            .any(
              (ability) =>
                  GameEngine(catalog)
                      .canActivate(projected, board.seat, card, ability),
            );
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
        faded: !isHighlighted && !isSelected && !inBattle && _isChoosing,
        inBattle: inBattle,
        onTap: active.isInteractive ? () => onBoardTap(card.instanceId) : null,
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

    final cubit = context.read<TableCubit>();
    final canAttackFrom =
        isBottom &&
        active.isViewerMainPhase &&
        hints.attackTargetsByAttacker.containsKey(card.instanceId);
    final wrappedSource = canAttackFrom
        ? _draggableCard(
            data: AttackerCardDrag(card.instanceId),
            definition: def,
            words: catalog.words,
            instance: card,
            effectivePower: power,
            effectiveCost: cost,
            grantedKeywords: grantedKeywords,
            width: metrics.cardWidth,
            inPlay: true,
            child: hoverable,
          )
        : hoverable;

    if (!active.isViewerMainPhase) return wrappedSource;
    final colors = context.colors;
    return DragTarget<TableDragPayload>(
      onWillAcceptWithDetails: (d) => switch (d.data) {
        EnergyTokenDrag() =>
          isBottom && hints.energyTargetIds.contains(card.instanceId),
        AttackerCardDrag(:final instanceId) =>
          !isBottom &&
              (hints.attackTargetsByAttacker[instanceId]?.contains(
                    card.instanceId,
                  ) ??
                  false),
        HandCardDrag() => false,
      },
      onAcceptWithDetails: (d) => switch (d.data) {
        EnergyTokenDrag() => unawaited(
          cubit.submitAction(
            AttachEnergyAction(targetInstanceId: card.instanceId),
          ),
        ),
        AttackerCardDrag(:final instanceId) => unawaited(
          cubit.submitAction(
            DeclareAttackAction(
              attackerInstanceId: instanceId,
              targetInstanceId: card.instanceId,
            ),
          ),
        ),
        HandCardDrag() => null,
      },
      builder: (_, candidate, _) => candidate.isEmpty
          ? wrappedSource
          : DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.brand, width: 3),
              ),
              child: wrappedSource,
            ),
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
        !isBottom && active.selectedAttackerInstanceId != null;
  }

  bool _isCardHighlighted(CardInstance card, TableLegalHints hints) {
    if (!active.isInteractive) return false;
    if (isMakingRoom) return isBottom && board.characters.contains(card);
    final projected = active.projectedState;
    final viewerSeat = projected.viewer.seat;
    if (viewerSeat == null) return false;
    if (projected.pendingPrompt
        case VisiblePrompt(:final SelectTargetsPrompt prompt)
        when prompt.player == viewerSeat) {
      return hints.promptTargetIds.contains(card.instanceId);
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
    if (active.selectedAttackerInstanceId case final attackerId?
        when board.seat != viewerSeat) {
      return hints.attackTargetsByAttacker[attackerId]?.contains(
            card.instanceId,
          ) ??
          false;
    }
    if (active.isViewerMainPhase && board.seat == viewerSeat) {
      return hints.attackTargetsByAttacker.containsKey(card.instanceId);
    }
    return false;
  }
}

/// Who a player is, how many cards they hold, and their Energy, in a line.
class const _PlayerLine({
  required final TableActive active,
  required final ProjectedPlayerBoard board,
  required final String handle,
  required final GameWords words,
  required final bool compact,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: .scaleDown,
    child: Row(
      spacing: 10,
      children: [
        Text(
          handle,
          style: context.texts.name.copyWith(
            color: active.projectedState.activePlayer == board.seat
                ? context.colors.brand
                : null,
          ),
        ),
        EffectAnchor(
          place: .hand(board.seat),
          child: Row(
            spacing: 3,
            children: [
              for (var i = 0; !compact && i < board.handCount.clamp(0, 7); i++)
                const CardBackTile(width: 16, height: 22),
              Text('Hand: ${board.handCount}', style: context.texts.small),
            ],
          ),
        ),
        EffectAnchor(
          place: .energy(board.seat),
          child: EnergyTokens(
            board: board,
            label: words.energy,
            compact: compact,
          ),
        ),
      ],
    ),
  );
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
    required this.life,
    required this.catalog,
    required this.width,
    required this.height,
    required this.onInspectFaceUp,
  });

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
    return AnimatedContainer(
      key: const ValueKey('corsair_life_column'),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor, width: _flashDelta != 0 ? 2 : 1),
      ),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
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
                          width: mini,
                          height: mini * 1.45,
                          label: '▲',
                        ),
                      )
                    else
                      CardBackTile(width: mini, height: mini * 1.45),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenterBattlefieldBanner extends StatelessWidget {
  const _CenterBattlefieldBanner({
    required this.active,
    required this.catalog,
    required this.compact,
    required this.pendingMultiTargets,
    required this.onConfirmMultiTargets,
    required this.onCancelRoom,
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;
  final List<String> pendingMultiTargets;
  final VoidCallback onConfirmMultiTargets;

  /// Leaves the card in the hand for which a Character should make room.
  final VoidCallback? onCancelRoom;

  @override
  Widget build(BuildContext context) {
    final projected = active.projectedState;
    final colors = context.colors;

    if (projected.isGameOver) {
      final winnerHandle = projected.winner == null
          ? 'Draw'
          : active.handleOf(projected.winner!);
      final reason = switch (projected.endReason) {
        .zeroLifeDamage => 'Zero ${catalog.words.life} Damage',
        .deckOut => 'Deck Out',
        .concede => 'Conceded',
        .disconnectForfeit => 'Disconnect Forfeit',
        null => 'Match Ended',
      };
      final cubit = context.read<TableCubit>();
      final hasLocalReplay =
          (active.mode == .soloBot || active.mode == .goldfish) &&
          cubit.buildLocalReplay() != null;
      return _BannerCard(
        key: const ValueKey('corsair_game_over_banner'),
        background: colors.brandSoft,
        foreground: colors.onBrandSoft,
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Icon(RealmIcons.trophy, color: colors.onBrandSoft),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Winner: $winnerHandle ($reason)',
                    style: context.texts.name.copyWith(
                      color: colors.onBrandSoft,
                      fontWeight: .w700,
                    ),
                  ),
                ),
              ],
            ),
            if (hasLocalReplay)
              Wrap(
                alignment: .center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Semantics(
                    identifier: 'corsair_watch_local_replay',
                    child: RealmButton(
                      key: const ValueKey('corsair_watch_local_replay'),
                      onPressed: () {
                        RealmToasts.of(context).clear();
                        unawaited(cubit.openLocalReplay());
                      },
                      icon: const Icon(RealmIcons.arrowCounterClockwise),
                      child: const Text('Watch Replay'),
                    ),
                  ),
                  Semantics(
                    identifier: 'corsair_copy_local_replay',
                    child: RealmButton.outline(
                      key: const ValueKey('corsair_copy_local_replay'),
                      onPressed: () =>
                          unawaited(_copyLocalReplayJson(context, cubit)),
                      icon: const Icon(RealmIcons.copy),
                      child: const Text('Copy Replay JSON'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      );
    }

    if (projected.pendingPrompt case final prompt?) {
      return _PromptBanner(
        active: active,
        prompt: prompt,
        catalog: catalog,
        pendingMultiTargets: pendingMultiTargets,
        onConfirmMultiTargets: onConfirmMultiTargets,
      );
    }

    if (onCancelRoom case final cancel?) {
      return _BannerCard(
        key: const ValueKey('corsair_room_banner'),
        background: colors.emberSoft,
        foreground: colors.onEmberSoft,
        child: _PromptLayout(
          children: [
            _PromptHeader(
              title: 'Which ${catalog.words.character} makes room?',
            ),
            Align(
              child: Semantics(
                identifier: 'corsair_cancel_room',
                child: RealmButton.outline(
                  key: const ValueKey('corsair_cancel_room'),
                  onPressed: cancel,
                  child: const Text('Cancel'),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (projected.battle case final battle?) {
      return _BattleBanner(active: active, battle: battle, catalog: catalog);
    }

    final words = catalog.words;
    final hint = switch (active.mode) {
      .replay =>
        'Replay Mode · Step ${active.replayStep ?? 0} of '
            '${active.replayTotalSteps ?? 0}',
      _ when active.attachingEnergy =>
        'Tap your ${words.leader} or one of your ${words.characters} to attach '
            '+1 ${words.energy}.',
      _ when active.selectedAttackerInstanceId != null => _selectedBoardHint(
        active,
        catalog,
      ),
      _ when active.isViewerMainPhase => _phaseHint(active, catalog),
      _ => 'Waiting on ${active.handleOf(projected.activePlayer)}...',
    };

    return _BannerCard(
      key: const ValueKey('corsair_center_hint_banner'),
      background: colors.ground,
      foreground: colors.ink,
      child: Text(
        projected.nextTurnOf == null || projected.isGameOver
            ? hint
            : '$hint Another turn follows.',
        style:
            (compact || TableMetrics.isShort(MediaQuery.sizeOf(context).height)
                    ? context.texts.small
                    : context.texts.body)
                .copyWith(color: colors.ink),
        textAlign: .center,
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
                  Text(
                    '${catalog.words.triggers} (${triggers.length})',
                    key: const ValueKey('corsair_trigger_queue_count'),
                    style: context.texts.small.copyWith(
                      color: colors.onLeafSoft,
                      fontWeight: .w700,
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
                            Text(
                              active.handleOf(t.controller),
                              style: labelSmall.copyWith(color: colors.inkSoft),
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
      .insteadOfKo || .insteadOfLeaving => 'Instead',
    };

class _PromptBanner extends StatelessWidget {
  const _PromptBanner({
    required this.active,
    required this.prompt,
    required this.catalog,
    required this.pendingMultiTargets,
    required this.onConfirmMultiTargets,
  });

  final TableActive active;
  final ProjectedPrompt prompt;
  final CardCatalog catalog;
  final List<String> pendingMultiTargets;
  final VoidCallback onConfirmMultiTargets;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cubit = context.read<TableCubit>();
    final viewerSeat = active.projectedState.viewer.seat;

    if (prompt is WaitingOnOpponentPrompt ||
        !active.isInteractive ||
        prompt.player != viewerSeat) {
      return _BannerCard(
        key: const ValueKey('corsair_waiting_prompt_banner'),
        background: colors.leafSoft,
        foreground: colors.onLeafSoft,
        child: Text(
          'Waiting on ${active.handleOf(prompt.player)} to respond...',
          style: context.texts.body.copyWith(color: colors.onLeafSoft),
          textAlign: .center,
        ),
      );
    }

    final visible = (prompt as VisiblePrompt).prompt;
    return _BannerCard(
      key: const ValueKey('corsair_prompt_banner'),
      background: colors.emberSoft,
      foreground: colors.onEmberSoft,
      child: switch (visible) {
        ChooseTurnOrderPrompt() => _PromptLayout(
          children: [
            const _PromptHeader(
              title: 'Turn Order',
              instructions:
                  'You won the roll. Choose whether to play first or second.',
            ),
            Wrap(
              alignment: .center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Semantics(
                  identifier: 'corsair_go_first',
                  child: RealmButton(
                    key: const ValueKey('corsair_go_first'),
                    onPressed: () => unawaited(
                      cubit.submitAction(
                        const ChooseTurnOrderAction(goFirst: true),
                      ),
                    ),
                    child: const Text('Go First'),
                  ),
                ),
                Semantics(
                  identifier: 'corsair_go_second',
                  child: RealmButton.outline(
                    key: const ValueKey('corsair_go_second'),
                    onPressed: () => unawaited(
                      cubit.submitAction(
                        const ChooseTurnOrderAction(goFirst: false),
                      ),
                    ),
                    child: const Text('Go Second'),
                  ),
                ),
              ],
            ),
          ],
        ),
        MulliganPrompt() => _PromptLayout(
          children: [
            const _PromptHeader(
              title: 'Opening Hand',
              instructions:
                  'Keep your opening hand or mulligan once for a new draw.',
            ),
            Wrap(
              alignment: .center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Semantics(
                  identifier: 'corsair_keep_hand',
                  child: RealmButton(
                    key: const ValueKey('corsair_keep_hand'),
                    onPressed: () => unawaited(
                      cubit.submitAction(const MulliganAction(keepHand: true)),
                    ),
                    child: const Text('Keep Hand'),
                  ),
                ),
                Semantics(
                  identifier: 'corsair_mulligan',
                  child: RealmButton.outline(
                    key: const ValueKey('corsair_mulligan'),
                    onPressed: () => unawaited(
                      cubit.submitAction(const MulliganAction(keepHand: false)),
                    ),
                    child: const Text('Mulligan'),
                  ),
                ),
              ],
            ),
          ],
        ),
        ConfirmAbilityPrompt(:final trigger) => _ConfirmAbilityPromptBody(
          card: catalog.require(trigger.sourceCardId),
          saved: switch (trigger.saves) {
            final id? => active.projectedState.findInPlay(id)?.$2,
            null => null,
          },
          catalog: catalog,
        ),
        final ChooseOptionPrompt prompt => _ChooseOptionPromptBody(
          prompt: prompt,
          card: _cardIn(active.projectedState, prompt.sourceInstanceId),
          catalog: catalog,
        ),
        final SelectTargetsPrompt targetPrompt => _SelectTargetsPromptBody(
          active: active,
          prompt: targetPrompt,
          catalog: catalog,
          pendingMultiTargets: pendingMultiTargets,
          onConfirmMultiTargets: onConfirmMultiTargets,
        ),
        // The cards are on a panel above the table.
        ArrangeCardsPrompt() ||
        LifeTriggerPrompt() ||
        SelectFromRevealedPrompt() => const _PromptHeader(title: 'Your choice'),
      },
    );
  }
}

/// What is asked, and the buttons for it: in one line where there is room, so
/// that the cards around it stay where they are.
class const _PromptLayout({required final List<Widget> children})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth < 1000
        ? Column(
            crossAxisAlignment: .stretch,
            mainAxisSize: .min,
            spacing: 6,
            children: children,
          )
        : Row(
            mainAxisAlignment: .center,
            spacing: 20,
            children: [for (final child in children) Flexible(child: child)],
          ),
  );
}

class _PromptHeader extends StatelessWidget {
  const _PromptHeader({
    required this.title,
    this.instructions = '',
    this.targetCountLabel,
  });

  final String title;
  final String instructions;
  final String? targetCountLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      mainAxisSize: .min,
      spacing: 2,
      children: [
        Wrap(
          alignment: .center,
          crossAxisAlignment: .center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              title,
              key: const ValueKey('corsair_prompt_step_title'),
              style: context.texts.name.copyWith(
                color: colors.onEmberSoft,
                fontWeight: .w700,
              ),
              textAlign: .center,
            ),
            if (targetCountLabel case final label?)
              DecoratedBox(
                key: const ValueKey('corsair_target_count'),
                decoration: BoxDecoration(
                  color: colors.ground,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    label,
                    style: context.texts.tiny.copyWith(
                      color: colors.ink,
                      fontWeight: .w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (instructions.isNotEmpty)
          Text(
            instructions,
            key: const ValueKey('corsair_prompt_instructions'),
            style: context.texts.small.copyWith(color: colors.onEmberSoft),
            textAlign: .center,
          ),
      ],
    );
  }
}

class _ConfirmAbilityPromptBody extends StatelessWidget {
  const _ConfirmAbilityPromptBody({
    required this.card,
    required this.saved,
    required this.catalog,
  });

  final CardDefinition card;

  /// The card that stays in play if the player says yes.
  final CardInstance? saved;
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        _PromptHeader(
          title: switch (saved) {
            final saved? =>
              'Use the ability of ${card.nameWithId} to keep '
                  '${catalog.require(saved.cardId).nameWithId} in play?',
            null => 'Use the ability of ${card.nameWithId}?',
          },
          instructions: card.effectText,
        ),
        Wrap(
          alignment: .center,
          spacing: 12,
          runSpacing: 8,
          children: [
            RealmButton(
              key: const ValueKey('corsair_use_ability'),
              onPressed: () => unawaited(
                cubit.submitAction(const ConfirmAbilityAction(use: true)),
              ),
              child: const Text('Use It'),
            ),
            RealmButton.outline(
              key: const ValueKey('corsair_skip_ability'),
              onPressed: () => unawaited(
                cubit.submitAction(const ConfirmAbilityAction(use: false)),
              ),
              child: const Text('Skip'),
            ),
          ],
        ),
      ],
    );
  }
}

class _ChooseOptionPromptBody extends StatelessWidget {
  const _ChooseOptionPromptBody({
    required this.prompt,
    required this.card,
    required this.catalog,
  });

  final ChooseOptionPrompt prompt;

  /// The card that asks, if this player can see it.
  final CardInstance? card;
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final def = card == null ? null : catalog.require(card!.cardId);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        _PromptHeader(
          title: def == null ? 'Choose One' : '${def.nameWithId}: Choose One',
          instructions: switch (def) {
            null => 'What happens next?',
            _
                when def.abilities.any(
                  (a) => a.id == prompt.abilityId && a.trigger == .lifeTrigger,
                ) =>
              def.triggerText,
            _ => def.effectText,
          },
        ),
        Wrap(
          alignment: .center,
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final (index, label) in prompt.labels.indexed)
              RealmButton.outline(
                key: ValueKey('corsair_option_$index'),
                onPressed: () =>
                    unawaited(cubit.submitAction(ChooseOptionAction(index))),
                child: Text(label),
              ),
          ],
        ),
      ],
    );
  }
}

/// The Life card that was hit, and what to do with it.
class const _LifeTriggerPanel({
  required final CardInstance lifeCard,
  required final CardCatalog catalog,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final def = catalog.require(lifeCard.cardId);
    final cubit = context.read<TableCubit>();
    final words = catalog.words;
    return CardPanel(
      title: '${words.life} [${words.trigger}]',
      note: def.nameWithId,
      actions: [
        Semantics(
          identifier: 'corsair_add_to_hand',
          child: RealmButton.outline(
            key: const ValueKey('corsair_add_to_hand'),
            onPressed: () => unawaited(
              cubit.submitAction(
                const ResolveLifeTriggerAction(activateTrigger: false),
              ),
            ),
            child: const Text('Add to Hand'),
          ),
        ),
        Semantics(
          identifier: 'corsair_activate_trigger',
          child: RealmButton(
            key: const ValueKey('corsair_activate_trigger'),
            onPressed: () => unawaited(
              cubit.submitAction(
                const ResolveLifeTriggerAction(activateTrigger: true),
              ),
            ),
            child: Text('Activate [${words.trigger}]'),
          ),
        ),
      ],
      child: Column(
        spacing: 8,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => Center(
                child: LargeCard(
                  definition: def,
                  words: words,
                  width: cardWidthFor(1, box.biggest, most: 400),
                ),
              ),
            ),
          ),
          if (def.triggerText.isNotEmpty)
            Text(
              def.triggerText,
              textAlign: .center,
              style: context.texts.body,
            ),
        ],
      ),
    );
  }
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

class _SelectTargetsPromptBody extends StatelessWidget {
  const _SelectTargetsPromptBody({
    required this.active,
    required this.prompt,
    required this.catalog,
    required this.pendingMultiTargets,
    required this.onConfirmMultiTargets,
  });

  final TableActive active;
  final SelectTargetsPrompt prompt;
  final CardCatalog catalog;
  final List<String> pendingMultiTargets;
  final VoidCallback onConfirmMultiTargets;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final chosen = pendingMultiTargets.length;
    final SelectTargetsPrompt(:maxTargets, :minTargets) = prompt;
    final needed = minTargets == maxTargets
        ? '$minTargets'
        : '$minTargets–$maxTargets';
    return _PromptLayout(
      children: [
        _PromptHeader(
          title: targetTitle(prompt.pendingEffect, words: catalog.words),
          targetCountLabel: maxTargets > 1 ? '$chosen / $needed' : null,
          instructions: togetherLabel(prompt.pendingEffect).trim(),
        ),
        Wrap(
          alignment: .center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in const [
              ReturnEnergyEffect.active,
              ReturnEnergyEffect.rested,
            ])
              if (prompt.candidateInstanceIds.contains(id))
                RealmPressable(
                  key: ValueKey('corsair_target_$id'),
                  corners: BorderRadius.circular(24),
                  onPressed: () => unawaited(
                    cubit.submitAction(
                      SelectTargetsAction(targetInstanceIds: [id]),
                    ),
                  ),
                  child: Semantics(
                    label: id == ReturnEnergyEffect.active
                        ? 'Active ${catalog.words.energy}'
                        : 'Rested ${catalog.words.energy}',
                    child: SizedBox.square(
                      dimension: 48,
                      child: Center(
                        child: EnergyToken(
                          active: id == ReturnEnergyEffect.active,
                          size: 38,
                        ),
                      ),
                    ),
                  ),
                ),
            if (minTargets == 0) const _SkipTargetsButton(),
            if (maxTargets > 1)
              Semantics(
                identifier: 'corsair_confirm_targets',
                child: RealmButton(
                  key: const ValueKey('corsair_confirm_targets'),
                  onPressed: chosen >= minTargets && chosen > 0
                      ? onConfirmMultiTargets
                      : null,
                  child: const Text('Confirm'),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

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

class _BattleBanner extends StatelessWidget {
  const _BattleBanner({
    required this.active,
    required this.battle,
    required this.catalog,
  });

  final TableActive active;
  final ActiveBattle battle;
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final projected = active.projectedState;
    final cubit = context.read<TableCubit>();

    final attackerFound = projected.findInPlay(battle.attackerInstanceId);
    final targetFound = projected.findInPlay(battle.targetInstanceId);
    final attackerDef = attackerFound == null
        ? null
        : catalog.require(attackerFound.$2.cardId);
    final targetDef = targetFound == null
        ? null
        : catalog.require(targetFound.$2.cardId);
    final attackerName = attackerDef?.nameWithId ?? 'Attacker';
    final targetName = targetDef?.nameWithId ?? 'Defender';
    final attackerPower = attackerFound == null
        ? 0
        : projected.effectivePower(attackerFound.$1, attackerFound.$2, catalog);
    final defenderPower = targetFound == null
        ? 0
        : projected.effectivePower(targetFound.$1, targetFound.$2, catalog);
    final hasCombatants = attackerFound != null && targetFound != null;

    final attackerKeywords = {
      ...?attackerDef?.keywords,
      if (attackerFound != null)
        ...projected.grantedKeywords(attackerFound.$2, catalog),
    };
    final attackerCombatKeywords = [
      for (final keyword in const <CardKeyword>[
        .doubleAttack,
        .banish,
        .evasive,
      ])
        if (attackerKeywords.contains(keyword)) keyword,
    ];
    final defenderBoard = projected.boardOf(battle.defenderSeat);
    final rules = catalog.rules;
    final hits = attackerKeywords.contains(CardKeyword.doubleAttack) ? 2 : 1;
    final isLethalAttack =
        targetDef?.type == .leader &&
        defenderBoard.life.length <= (rules.lifeLoss == .atZero ? hits : 0);
    final powerGap = attackerPower - defenderPower;
    final isDefending = rules.tieHits ? powerGap < 0 : powerGap <= 0;
    // Counters come in thousands in games whose power does, too.
    final neededCounter = !rules.tieHits
        ? powerGap
        : powerGap % 1000 == 0 && attackerPower >= 1000
        ? powerGap + 1000
        : powerGap + 1;
    final outcomeLabel = isDefending
        ? 'Defending (+${defenderPower - attackerPower})'
        : 'Need +$neededCounter to defend';

    return _BannerCard(
      key: const ValueKey('corsair_battle_banner'),
      background: colors.dangerSoft,
      foreground: colors.onDangerSoft,
      child: _PromptLayout(
        children: [
          Wrap(
            alignment: .center,
            crossAxisAlignment: .center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '$attackerName, $attackerPower power vs '
                '$targetName, $defenderPower power',
                style: context.texts.name.copyWith(
                  color: colors.onDangerSoft,
                  fontWeight: .w700,
                ),
                textAlign: .center,
              ),
              _HeaderBadge(
                label:
                    'Step: ${(battle.step == .counter ? catalog.words.counter : battle.step.name).toUpperCase()}',
                background: colors.ground,
                foreground: colors.ink,
              ),
              if (hasCombatants)
                _HeaderBadge(
                  key: const ValueKey('corsair_battle_outcome_badge'),
                  label: outcomeLabel,
                  background: isDefending ? colors.leafSoft : colors.emberSoft,
                  foreground: isDefending
                      ? colors.onLeafSoft
                      : colors.onEmberSoft,
                ),
              if (isLethalAttack)
                _HeaderBadge(
                  key: const ValueKey('corsair_battle_lethal_badge'),
                  label: 'LETHAL',
                  background: colors.danger,
                  foreground: colors.onDanger,
                ),
              if (battle.counterPowerBonus > 0)
                _HeaderBadge(
                  key: const ValueKey('corsair_battle_counter_badge'),
                  label:
                      '+${battle.counterPowerBonus} ${catalog.words.counter}',
                  background: colors.emberSoft,
                  foreground: colors.onEmberSoft,
                ),
              for (final keyword in attackerCombatKeywords)
                _HeaderBadge(
                  key: ValueKey('corsair_battle_kw_${keyword.name}'),
                  label: cardKeywordLabel(keyword, catalog.words),
                  background: colors.brandSoft,
                  foreground: colors.onBrandSoft,
                ),
            ],
          ),
          if (active.isViewerDefending && battle.step == .block)
            Wrap(
              alignment: .center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Semantics(
                  identifier: 'corsair_no_block',
                  child: RealmButton(
                    key: const ValueKey('corsair_no_block'),
                    onPressed: () => unawaited(
                      cubit.submitAction(const DeclareBlockerAction()),
                    ),
                    child: const Text('No Block'),
                  ),
                ),
              ],
            )
          else if (active.isViewerDefending && battle.step == .counter)
            Wrap(
              alignment: .center,
              crossAxisAlignment: .center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Text(
                  'Tap a card with ${catalog.words.counter} in hand, or pass:',
                  style: context.texts.small.copyWith(
                    color: colors.onDangerSoft,
                  ),
                ),
                Semantics(
                  identifier: 'corsair_pass_counter',
                  child: RealmButton(
                    key: const ValueKey('corsair_pass_counter'),
                    onPressed: () => unawaited(
                      cubit.submitAction(const PassCounterStepAction()),
                    ),
                    child: Text('Pass ${catalog.words.counter}'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.background,
    required this.foreground,
    required this.child,
    super.key,
  });

  final Color background;
  final Color foreground;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: foreground),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: TableMetrics.isShort(MediaQuery.sizeOf(context).height)
                ? 26
                : 40,
          ),
          child: Center(heightFactor: 1, child: child),
        ),
      ),
    ),
  );
}

/// The hand and the player's own Energy, with the buttons of a turn: beside the
/// hand on a wide screen, and below it on a phone.
class const _PlayerHandAndControlsDock({
  required final TableActive active,
  required final CardCatalog catalog,
  required final bool compact,
  required final TableMetrics metrics,
  required final List<String> pendingMultiTargets,

  /// The card of the hand for which a Character has to make room.
  required final String? waiting,

  /// Plays a card of the hand.
  required final ValueChanged<String> onPlay,

  /// Chooses a card of the hand that the match asks for.
  required final ValueChanged<String> onPick,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final words = catalog.words;
    final attach = !active.opponentActing && !catalog.rules.uses(.attach)
        ? null
        : Semantics(
            identifier: active.opponentActing
                ? 'corsair_skip_opponent'
                : 'corsair_attach_energy',
            // Not in the place of End Turn, which a late tap would then press.
            child: active.opponentActing
                ? RealmButton.soft(
                    key: const ValueKey('corsair_skip_opponent'),
                    onPressed: cubit.skipOpponentSteps,
                    child: const Text('Skip'),
                  )
                : active.attachingEnergy
                ? RealmButton.soft(
                    key: const ValueKey('corsair_attach_energy'),
                    onPressed: cubit.toggleAttachEnergyMode,
                    child: Text('Cancel +1 ${words.energy}'),
                  )
                : active.allows(.attach, catalog) &&
                      active.bottomBoard.activeEnergy > 0
                ? Draggable<TableDragPayload>(
                    data: const EnergyTokenDrag(),
                    feedback: RealmTag(
                      tone: .brand,
                      child: Text('+1 ${words.energy}'),
                    ),
                    child: RealmButton.outline(
                      key: const ValueKey('corsair_attach_energy'),
                      onPressed: cubit.toggleAttachEnergyMode,
                      child: Text('+1 ${words.energy}'),
                    ),
                  )
                : RealmButton.outline(
                    key: const ValueKey('corsair_attach_energy'),
                    onPressed: null,
                    child: Text('+1 ${words.energy}'),
                  ),
          );
    final endTurn = Semantics(
      identifier: 'corsair_end_turn',
      child: RealmButton(
        key: const ValueKey('corsair_end_turn'),
        onPressed: active.isViewerMainPhase
            ? () => unawaited(cubit.endTurn())
            : null,
        child: Text(_endLabel(active, catalog)),
      ),
    );
    final hand = active.bottomBoard.visibleHand == null
        ? const SizedBox.shrink()
        : _HandCards(
            active: active,
            catalog: catalog,
            metrics: metrics,
            chosen: pendingMultiTargets,
            waiting: waiting,
            onPlay: onPlay,
            onPick: onPick,
          );
    Widget energy({bool large = false}) => EffectAnchor(
      place: .energy(active.bottomSeat),
      child: EnergyTokens(
        board: active.bottomBoard,
        label: words.energy,
        compact: compact,
        stacked: !compact,
        large: large,
      ),
    );
    if (compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
        child: Column(
          crossAxisAlignment: .stretch,
          mainAxisSize: .min,
          spacing: 4,
          children: [
            hand,
            Row(
              spacing: 6,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: .scaleDown,
                    alignment: .centerLeft,
                    child: active.bottomBoard.visibleHand == null
                        ? null
                        : energy(),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.7,
                  ),
                  child: FittedBox(
                    fit: .scaleDown,
                    child: Row(spacing: 6, children: [?attach, endTurn]),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    final short = TableMetrics.isShort(MediaQuery.sizeOf(context).height);
    return LayoutBuilder(
      builder: (context, box) {
        final grow = MediaQuery.textScalerOf(context).scale(10) / 10;
        final side = (box.maxWidth * 0.15).clamp(
          124.0 * grow.clamp(1, 1.5),
          280.0,
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(
            spacing: 12,
            children: [
              SizedBox(
                width: side,
                child: Column(
                  crossAxisAlignment: .start,
                  mainAxisSize: .min,
                  spacing: 8,
                  children: [
                    if (!short && active.bottomBoard.visibleHand != null)
                      Text(
                        active.bottomHandle,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: context.texts.name,
                      ),
                    if (active.bottomBoard.visibleHand != null)
                      energy(large: side >= 270),
                    if (!short) ?attach,
                  ],
                ),
              ),
              Expanded(child: hand),
              if (short)
                Row(spacing: 6, children: [?attach, endTurn])
              else
                SizedBox(
                  width: side,
                  child: Column(
                    crossAxisAlignment: .end,
                    mainAxisSize: .min,
                    spacing: 8,
                    children: [
                      _SelectionActions(
                        active: active,
                        catalog: catalog,
                        onPlay: onPlay,
                      ),
                      endTurn,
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

/// The cards of the hand: side by side while there is room, and then on top of
/// each other, but never so much that one cannot be told or tapped.
class const _HandCards({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableMetrics metrics,

  /// The cards that are chosen for what the match asks.
  required final List<String> chosen,

  /// The card for which a Character has to make room.
  required final String? waiting,
  required final ValueChanged<String> onPlay,
  required final ValueChanged<String> onPick,
}) extends StatelessWidget {
  bool _isUp(CardInstance card) =>
      active.selectedHandInstanceId == card.instanceId ||
      waiting == card.instanceId ||
      chosen.contains(card.instanceId);

  @override
  Widget build(BuildContext context) {
    final hand = active.bottomBoard.visibleHand!;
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
                    for (final (i, card) in hand.indexed)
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
    final cost = projected.effectiveCost(card, catalog);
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
        asked is SelectTargetsPrompt &&
        asked.candidateInstanceIds.contains(card.instanceId);
    final isChoosing =
        asked is SelectTargetsPrompt ||
        active.isViewerDefending && projected.battle?.step == .counter;
    final isSelected = active.selectedHandInstanceId == card.instanceId;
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
          place: placeAmong(chosen, card.instanceId),
          highlighted: isAsked || canCounter || canPlay,
          faded: !isAsked && !canCounter && isChoosing,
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
    return _draggableCard(
      data: HandCardDrag(instanceId: card.instanceId, type: def.type),
      definition: def,
      words: words,
      instance: card,
      effectiveCost: cost,
      width: metrics.handCardWidth,
      child: tile,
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
      // Another tap on the card would use it.
      onClose: context.read<TableCubit>().clearSelection,
    );
    final inHand = actions.handCard;
    if (inHand != null) {
      return CardPreview(
        key: const ValueKey('corsair_selection_tray'),
        card: PreviewedCard(
          definition: catalog.require(inHand.cardId),
          words: catalog.words,
          cost: active.projectedState.effectiveCost(inHand, catalog),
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

  /// Lets go of the chosen card.
  final VoidCallback? onClose,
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
                  'Play (${projected.effectiveCost(selectedHandCard, catalog)})',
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
                effectiveCost: projected.effectiveCost(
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
              _buildBoardActivateButton(
                cubit: cubit,
                projected: projected,
                card: selectedBoardCard,
                ability: ability,
                words: words,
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
                final canActivate =
                    active.allows(.activate, catalog) &&
                    selectedBoardAbilities.any(
                      (ability) => GameEngine(catalog).canActivate(
                        projected,
                        active.bottomSeat,
                        selectedBoardCard,
                        ability,
                      ),
                    );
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
        if (onClose != null && selectedHandCard != null)
          Semantics(
            identifier: 'corsair_close_tray',
            child: RealmButton.outline(
              key: const ValueKey('corsair_close_tray'),
              onPressed: onClose,
              child: const Text('Close'),
            ),
          ),
      ],
    );
  }

  Widget _buildBoardActivateButton({
    required TableCubit cubit,
    required ProjectedGameState projected,
    required CardInstance card,
    required CardAbility ability,
    required GameWords words,
  }) {
    final alreadyUsed =
        ability.oncePerTurn &&
        card.usedOncePerTurnAbilityIds.contains(ability.id);
    final canUse = GameEngine(catalog)
        .canActivate(projected, active.bottomSeat, card, ability);
    return Semantics(
      identifier: 'corsair_board_activate_${ability.id}',
      child: RealmButton.soft(
        key: ValueKey('corsair_board_activate_${ability.id}'),
        onPressed: canUse
            ? () =>
                  unawaited(cubit.activateAbility(card.instanceId, ability.id))
            : null,
        child: Text(
          activateMainLabel(ability, words: words, alreadyUsed: alreadyUsed),
        ),
      ),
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
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cubit = context.read<TableCubit>();
    final step = active.replayStep ?? 0;
    final total = active.replayTotalSteps ?? 0;
    final viewer = active.projectedState.viewer;
    final visibleHand = active.bottomBoard.visibleHand;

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
              if (visibleHand != null && visibleHand.isNotEmpty)
                SizedBox(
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
                ),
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
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_prev'),
                        tooltip: 'Previous Step',
                        icon: const Icon(RealmIcons.chevronLeft),
                        onPressed: step > 0 ? () => cubit.stepReplay(-1) : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          'Step $step / $total',
                          key: const ValueKey('corsair_replay_step_label'),
                          style: context.texts.label,
                        ),
                      ),
                      RealmIconButton(
                        key: const ValueKey('corsair_replay_next'),
                        tooltip: 'Next Step',
                        icon: const Icon(RealmIcons.chevronRight),
                        onPressed: step < total
                            ? () => cubit.stepReplay(1)
                            : null,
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
                          onPressed: total > 0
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
  await cubit.loadReplay(record: record);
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

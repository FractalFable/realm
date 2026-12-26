import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import 'action_log_sheet.dart';
import 'card_art.dart';
import 'card_tile.dart';
import 'table_dialogs.dart';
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

/// Dragging a ready attacker onto an opponent Leader or rested Character.
final class const AttackerCardDrag(final String instanceId)
    extends TableDragPayload;

TableLegalHints _resolveHints(TableActive active, CardCatalog catalog) =>
    active.legalHints ??
    TableLegalHints.fromProjectedState(active.projectedState, catalog);

bool _canActivateMainAbility({
  required ProjectedGameState state,
  required PlayerSeat owner,
  required CardInstance card,
  required CardAbility ability,
  required CardCatalog catalog,
}) {
  if (card.attachedEnergy < ability.energyRequired) return false;
  if (ability.oncePerTurn &&
      card.usedOncePerTurnAbilityIds.contains(ability.id)) {
    return false;
  }
  final board = state.boardOf(owner);
  final opp = state.boardOf(owner.opponent);
  for (final condition in ability.conditions) {
    final met = switch (condition) {
      LifeAtMostCondition(:final count) => board.life.length <= count,
      HandAtMostCondition(:final count) => board.handCount <= count,
      ControlsTraitCondition(:final trait, :final minCount) =>
        [board.leader, ...board.characters, ?board.stage]
                .where((c) => catalog.require(c.cardId).traits.contains(trait))
                .length >=
            minCount,
      OpponentCharactersAtLeastCondition(:final count) =>
        opp.characters.length >= count,
    };
    if (!met) return false;
  }
  var neededActiveEnergy = 0;
  var neededAnyEnergy = 0;
  var neededHandTrash = 0;
  var neededLife = 0;
  for (final cost in ability.costs) {
    switch (cost) {
      case RestEnergyCost(:final amount):
        neededActiveEnergy += amount;
      case RestSelfCost():
        if (card.rested) return false;
      case TrashFromHandCost(:final count):
        neededHandTrash += count;
      case ReturnEnergyCost(:final amount):
        neededAnyEnergy += amount;
      case TrashSelfCost():
        if (state.findInPlay(card.instanceId) == null) return false;
      case TakeLifeCost(:final count):
        neededLife += count;
    }
  }
  if (board.activeEnergy < neededActiveEnergy) return false;
  if (board.activeEnergy + board.restedEnergy < neededAnyEnergy) {
    return false;
  }
  if (board.handCount < neededHandTrash) return false;
  if (board.life.length < neededLife) return false;
  return true;
}

String _formatActivateMainLabel(
  CardAbility ability, {
  required String resourceLabel,
  required bool alreadyUsed,
}) {
  final parts = <String>[
    if (ability.energyRequired > 0) '$resourceLabel x${ability.energyRequired}',
    for (final cost in ability.costs)
      switch (cost) {
        RestEnergyCost(:final amount) => 'Rest $amount $resourceLabel',
        RestSelfCost() => 'Rest Self',
        TrashFromHandCost(:final count) => 'Trash $count Hand',
        ReturnEnergyCost(:final amount) => 'Return $amount $resourceLabel',
        TrashSelfCost() => 'Trash Self',
        TakeLifeCost(:final count) => 'Take $count Life',
      },
  ];
  if (parts.isEmpty) {
    for (final condition in ability.conditions) {
      parts.add(switch (condition) {
        LifeAtMostCondition(:final count) => 'Life <=$count',
        HandAtMostCondition(:final count) => 'Hand <=$count',
        ControlsTraitCondition(:final trait, :final minCount) =>
          minCount > 1 ? '${minCount}x $trait' : trait,
        OpponentCharactersAtLeastCondition(:final count) =>
          'Opp Chars >=$count',
      });
    }
  }
  final base = parts.isEmpty
      ? 'Activate Main'
      : 'Activate (${parts.join(', ')})';
  return alreadyUsed ? '$base · Used' : base;
}

String _selectedBoardHint(TableActive active, CardCatalog catalog) {
  final selectedId = active.selectedAttackerInstanceId;
  if (selectedId == null) {
    return 'Tap opponent Leader or a rested Character to declare attack.';
  }
  final projected = active.projectedState;
  final found = projected.findInPlay(selectedId);
  if (found == null) {
    return 'Tap opponent Leader or a rested Character to declare attack.';
  }
  final (owner, card) = found;
  final def = catalog.require(card.cardId);
  final power = projected.effectivePower(owner, card, catalog);
  final canAttack = _resolveHints(
    active,
    catalog,
  ).attackTargetsByAttacker.containsKey(selectedId);
  if (canAttack) {
    return 'Attack with ${def.name} ($power) — tap opponent Leader or a '
        'rested Character.';
  }
  final hasMainAbility =
      owner == active.bottomSeat &&
      active.isViewerMainPhase &&
      def.abilitiesFor(.activateMain).isNotEmpty;
  if (hasMainAbility) {
    return '${def.name} ($power) selected — cannot attack right now; '
        'use Activate or Inspect below.';
  }
  return '${def.name} ($power) selected — cannot attack right now.';
}

Future<void> _playHandCardWithReplace(
  BuildContext context, {
  required TableActive active,
  required CardCatalog catalog,
  required String handInstanceId,
  required CardType cardType,
}) async {
  final cubit = context.read<TableCubit>();
  String? replaceId;
  if (cardType == .character &&
      active.bottomBoard.characters.length >= maxCharactersInPlay) {
    replaceId = await showReplaceCharacterDialog(
      context,
      characters: active.bottomBoard.characters,
      catalog: catalog,
    );
    if (replaceId == null) return;
  }
  await cubit.submitAction(
    PlayCardAction(
      handInstanceId: handInstanceId,
      trashCharacterInstanceId: replaceId,
    ),
  );
}

Widget _draggableCard({
  required TableDragPayload data,
  required CardDefinition definition,
  required String resourceLabel,
  required CardInstance instance,
  required double width,
  required Widget child,
  double? slotWidth,
  int? effectivePower,
  int? effectiveCost,
  Set<CardKeyword> grantedKeywords = const {},
}) => Draggable<TableDragPayload>(
  data: data,
  feedback: Opacity(
    opacity: 0.85,
    child: BoardCardTile(
      definition: definition,
      resourceLabel: resourceLabel,
      instance: instance,
      effectivePower: effectivePower,
      effectiveCost: effectiveCost,
      grantedKeywords: grantedKeywords,
      width: width,
      selected: true,
    ),
  ),
  childWhenDragging: Opacity(
    opacity: 0.35,
    child: BoardCardTile(
      definition: definition,
      resourceLabel: resourceLabel,
      instance: instance,
      effectivePower: effectivePower,
      effectiveCost: effectiveCost,
      grantedKeywords: grantedKeywords,
      width: width,
      slotWidth: slotWidth,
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
  bool _opponentCollapsed = false;
  // Until the player decides, the hand is open where there is room for it and
  // the match goes on.
  bool? _handSheetExpanded;
  bool _actionLogOpen = false;

  @override
  void didUpdateWidget(covariant _ActivePlaymat oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ProjectedGameState(:matchId, sequence: seq) =
        widget.active.projectedState;
    if (matchId != oldWidget.active.projectedState.matchId) {
      _handSheetExpanded = null;
    }
    if (_lastPromptSequence != seq) {
      _lastPromptSequence = seq;
      _pendingMultiTargets.clear();
    }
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
      child: Focus(autofocus: true, child: _buildScaffold(context)),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final active = widget.active;
    final catalog = widget.catalog;
    final resourceLabel = catalog.manifest.resourceLabel;
    return RealmPage(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 600;
            final metrics = TableMetrics.fit(
              constraints.biggest,
              textScale: MediaQuery.textScalerOf(context).scale(10) / 10,
            );
            final handOpen =
                _handSheetExpanded ??
                constraints.maxHeight >= 600 &&
                    !active.projectedState.isGameOver;

            return Column(
              crossAxisAlignment: .stretch,
              children: [
                _TopBar(
                  active: active,
                  resourceLabel: resourceLabel,
                  compact: isCompact,
                  onBack: widget.onBack,
                  nowMs: widget.nowMs,
                  onToggleActionLog: () => unawaited(_toggleActionLog()),
                ),
                if (active.reconnecting) const _ReconnectingBanner(),
                if (active.errorBanner case final banner?)
                  _ErrorBanner(
                    message: banner,
                    onDismiss: context.read<TableCubit>().clearErrorBanner,
                  ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: TableMetrics.maxWidth,
                      ),
                      child: SingleChildScrollView(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 8 : 16,
                          vertical: isCompact ? 6 : 10,
                        ),
                        child: Column(
                          crossAxisAlignment: .stretch,
                          spacing: isCompact ? 8 : 12,
                          children: [
                            _BoardZoneSection(
                              active: active,
                              board: active.topBoard,
                              handle: active.topHandle,
                              catalog: catalog,
                              compact: isCompact,
                              metrics: metrics,
                              isBottom: false,
                              collapsed: isCompact && _opponentCollapsed,
                              onToggleCollapse: isCompact
                                  ? () => setState(
                                      () => _opponentCollapsed =
                                          !_opponentCollapsed,
                                    )
                                  : null,
                              pendingMultiTargets: _pendingMultiTargets,
                              onBoardTap: _handleBoardCardTap,
                            ),
                            _CenterBattlefieldBanner(
                              active: active,
                              catalog: catalog,
                              compact: isCompact,
                              pendingMultiTargets: _pendingMultiTargets,
                              onToggleMultiTarget: _toggleMultiTarget,
                              onConfirmMultiTargets: _confirmMultiTargets,
                            ),
                            if (active
                                .projectedState
                                .pendingTriggers
                                .isNotEmpty)
                              _PendingTriggerQueueTray(
                                active: active,
                                catalog: catalog,
                                compact: isCompact,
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
                              onBoardTap: _handleBoardCardTap,
                            ),
                          ],
                        ),
                      ),
                    ),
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
                    handSheetExpanded: handOpen,
                    onToggleHandSheet: () =>
                        setState(() => _handSheetExpanded = !handOpen),
                  ),
              ],
            );
          },
        ),
      ),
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
      );
    } finally {
      _actionLogOpen = false;
    }
  }

  void _toggleMultiTarget(String instanceId, int maxTargets) {
    setState(() {
      if (_pendingMultiTargets.contains(instanceId)) {
        _pendingMultiTargets.remove(instanceId);
      } else if (_pendingMultiTargets.length < maxTargets) {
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
    final viewerSeat = active.projectedState.viewer.seat;
    if (active.projectedState.pendingPrompt
        case VisiblePrompt(:final SelectTargetsPrompt prompt)
        when viewerSeat != null &&
            prompt.player == viewerSeat &&
            prompt.maxTargets > 1) {
      if (prompt.candidateInstanceIds.contains(instanceId)) {
        _toggleMultiTarget(instanceId, prompt.maxTargets);
      }
      return;
    }
    unawaited(context.read<TableCubit>().tapBoardTarget(instanceId));
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.active,
    required this.resourceLabel,
    required this.compact,
    required this.onToggleActionLog,
    this.onBack,
    this.nowMs,
  });

  final TableActive active;
  final String resourceLabel;
  final bool compact;
  final VoidCallback onToggleActionLog;
  final VoidCallback? onBack;
  final int Function()? nowMs;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final projected = active.projectedState;
    final activeHandle = active.handleOf(projected.activePlayer);
    final phaseLabel = _phaseLabel(projected, resourceLabel);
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
    final players = Text(
      '${active.p1Handle} vs ${active.p2Handle}',
      maxLines: 1,
      overflow: .ellipsis,
      style: context.texts.small.copyWith(color: colors.ink),
    );
    final badges = Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: .center,
      children: [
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
        if (!compact) players,
      ],
    );
    final actions = <Widget>[
      if (isOnline && projected.viewer.seat != null)
        Semantics(
          identifier: 'corsair_emote_picker_button',
          child: RealmMenuButton<MatchEmote>(
            key: const ValueKey('corsair_emote_picker_button'),
            tooltip: 'Send emote',
            icon: const Icon(RealmIcons.smiley),
            onSelected: active.reconnecting
                ? null
                : (emote) =>
                      unawaited(context.read<TableCubit>().sendEmote(emote)),
            options: [
              for (final emote in MatchEmote.values)
                RealmOption<MatchEmote>(
                  key: ValueKey('corsair_emote_option_${emote.name}'),
                  value: emote,
                  child: Text(_emoteLabel(emote)),
                ),
            ],
          ),
        ),
      if (isOnline)
        Semantics(
          identifier: 'corsair_mute_emotes_button',
          child: RealmIconButton(
            key: const ValueKey('corsair_mute_emotes_button'),
            tooltip: active.emotesMuted ? 'Unmute emotes' : 'Mute emotes',
            icon: Icon(
              active.emotesMuted
                  ? RealmIcons.chatSlash
                  : RealmIcons.chatTeardrop,
            ),
            onPressed: context.read<TableCubit>().toggleMuteEmotes,
          ),
        ),
      Semantics(
        identifier: 'corsair_shortcuts_help',
        child: RealmIconButton(
          key: const ValueKey('corsair_shortcuts_help'),
          tooltip: 'Keyboard shortcuts',
          icon: const Icon(RealmIcons.keyboard),
          onPressed: () => unawaited(
            showShortcutsHelpDialog(context, resourceLabel: resourceLabel),
          ),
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
      if (active.isInteractive)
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

    return ColoredBox(
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.line)),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 16,
            vertical: compact ? 3 : 6,
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: .stretch,
                  spacing: 2,
                  children: [
                    Row(
                      children: [
                        ?backBtn,
                        Expanded(child: players),
                        ...actions,
                      ],
                    ),
                    badges,
                  ],
                )
              : Row(
                  children: [
                    ?backBtn,
                    Expanded(child: badges),
                    ...actions,
                  ],
                ),
        ),
      ),
    );
  }

  Future<void> _onConcede(BuildContext context) async {
    final cubit = context.read<TableCubit>();
    if (await confirmConcedeDialog(context)) {
      await cubit.concede();
    }
  }

  static String _phaseLabel(ProjectedGameState state, String resourceLabel) {
    if (state.battle case final battle?) {
      return switch (battle.step) {
        .attack => 'Battle: Attack',
        .block => 'Battle: Block',
        .counter => 'Battle: Counter',
        .damage => 'Battle: Damage',
      };
    }
    return switch (state.phase) {
      .chooseTurnOrder => 'Turn Order',
      .mulligan => 'Mulligan',
      .refresh => 'Refresh',
      .draw => 'Draw',
      .energy => resourceLabel,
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

class _EmotePill extends StatelessWidget {
  const _EmotePill({required this.seat, required this.emote});

  final PlayerSeat seat;
  final MatchEmote emote;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        key: ValueKey('corsair_emote_pill_${seat.name}'),
        decoration: BoxDecoration(
          color: colors.night,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Text(
            _emoteLabel(emote),
            style: context.texts.small.copyWith(
              color: colors.onNight,
              fontWeight: .w700,
            ),
          ),
        ),
      ),
    );
  }
}

String _emoteLabel(MatchEmote emote) => switch (emote) {
  .gg => 'GG',
  .nicePlay => 'Nice play!',
  .wellPlayed => 'Well played!',
  .thinking => 'Thinking…',
  .oops => 'Oops!',
};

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
    required this.onBoardTap,
    this.collapsed = false,
    this.onToggleCollapse,
  });

  final TableActive active;
  final ProjectedPlayerBoard board;
  final String handle;
  final CardCatalog catalog;
  final bool compact;
  final TableMetrics metrics;
  final bool isBottom;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;
  final List<String> pendingMultiTargets;
  final ValueChanged<String> onBoardTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final projected = active.projectedState;
    final resourceLabel = catalog.manifest.resourceLabel;
    final isActiveSeat = projected.activePlayer == board.seat;

    final statsStrip = _ZoneStatsRow(
      handle: handle,
      board: board,
      resourceLabel: resourceLabel,
      isActiveSeat: isActiveSeat,
      showHiddenHand: !isBottom || board.visibleHand == null,
      compact: compact,
      collapsed: collapsed,
      onToggleCollapse: onToggleCollapse,
    );

    final TableMetrics(:stacked, :gap, :slotWidth, :cardHeight) = metrics;
    final sideWidth = stacked
        ? slotWidth
        : MediaQuery.textScalerOf(context)
              .clamp(maxScaleFactor: 1.6)
              .scale(TableMetrics.sideWidth);
    final life = _LifeColumn(
      life: board.life,
      catalog: catalog,
      width: sideWidth,
      height: cardHeight,
      onInspectFaceUp: (def) => unawaited(
        showCardInspectorDialog(
          context,
          definition: def,
          resourceLabel: resourceLabel,
        ),
      ),
    );
    final pileHeight = stacked ? cardHeight : (cardHeight - gap) / 2;
    final piles = [
      CardPile(
        label: 'Deck',
        count: board.deckCount,
        width: sideWidth,
        height: pileHeight,
      ),
      CardPile(
        key: ValueKey('corsair_trash_${board.seat.name}'),
        label: 'Trash',
        count: board.trash.length,
        width: sideWidth,
        height: pileHeight,
        top: catalog[board.trash.lastOrNull?.cardId ?? ''],
        onPressed: () => unawaited(
          showTrashViewerDialog(
            context,
            title: '$handle Trash',
            cards: board.trash,
            catalog: catalog,
            artBuilder: CardArtScope.maybeOf(context),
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
      place(board.stage, 'stage', 'Stage', RealmIcons.castleTurret),
    ];
    final characters = [
      for (var i = 0; i < maxCharactersInPlay; i++)
        place(
          board.characters.elementAtOrNull(i),
          'char_$i',
          'Character ${i + 1}',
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
                  mainAxisAlignment: .spaceBetween,
                  spacing: gap,
                  children: row,
                ),
              ),
          ],
        ),
      ),
    );

    final zoneBox = DecoratedBox(
      decoration: BoxDecoration(
        color: isBottom
            ? Color.lerp(colors.surface, colors.brandSoft, 0.35)
            : colors.raised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActiveSeat ? colors.brand : colors.line,
          width: 2,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(compact ? 5 : 8),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: compact ? 4 : 6,
          children: isBottom
              ? [boardRows, statsStrip]
              : collapsed
              ? [
                  statsStrip,
                  Text(
                    'Life: ${board.life.length} · '
                    'Chars: ${board.characters.length}/$maxCharactersInPlay'
                    '${board.stage != null ? ' · Stage' : ''}',
                    key: const ValueKey('corsair_opponent_collapsed_summary'),
                    style: context.texts.small.copyWith(color: colors.inkSoft),
                  ),
                ]
              : [statsStrip, boardRows],
        ),
      ),
    );
    if (!isBottom || !active.isViewerMainPhase) {
      return _withEmoteOverlay(context, zoneBox);
    }
    return _withEmoteOverlay(
      context,
      DragTarget<TableDragPayload>(
        key: const ValueKey('corsair_own_board_drop_zone'),
        onWillAcceptWithDetails: (d) => d.data is HandCardDrag,
        onAcceptWithDetails: (d) {
          final payload = d.data;
          if (payload is HandCardDrag) {
            unawaited(
              _playHandCardWithReplace(
                context,
                active: active,
                catalog: catalog,
                handInstanceId: payload.instanceId,
                cardType: payload.type,
              ),
            );
          }
        },
        builder: (_, candidate, _) => candidate.isEmpty
            ? zoneBox
            : DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.ember, width: 2.5),
                ),
                child: zoneBox,
              ),
      ),
    );
  }

  Widget _withEmoteOverlay(BuildContext context, Widget child) {
    final seatEmote = active.activeEmote?.seat == board.seat
        ? active.activeEmote
        : null;
    final dur = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Stack(
      clipBehavior: .none,
      children: [
        child,
        Positioned(
          top: 4,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Align(
              alignment: .topCenter,
              child: AnimatedOpacity(
                opacity: seatEmote == null ? 0 : 1,
                duration: dur,
                child: seatEmote == null
                    ? const SizedBox.shrink()
                    : _EmotePill(seat: board.seat, emote: seatEmote.emote),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlayCardTile(BuildContext context, CardInstance card) {
    final projected = active.projectedState;
    final def = catalog.require(card.cardId);
    final power = projected.effectivePower(board.seat, card, catalog);
    final cost = def.cost == null
        ? null
        : projected.effectiveCost(card, catalog);
    final grantedKeywords = projected.grantedKeywordsFor(card.instanceId);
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
        active.isViewerMainPhase &&
        def
            .abilitiesFor(.activateMain)
            .any(
              (ability) => _canActivateMainAbility(
                state: projected,
                owner: board.seat,
                card: card,
                ability: ability,
                catalog: catalog,
              ),
            );
    final tile = BoardCardTile(
      key: ValueKey('corsair_card_${card.instanceId}'),
      definition: def,
      resourceLabel: catalog.manifest.resourceLabel,
      instance: card,
      effectivePower: power,
      effectiveCost: cost,
      grantedKeywords: grantedKeywords,
      width: metrics.cardWidth,
      slotWidth: metrics.slotWidth,
      cue: _cueFor(card),
      selected: isSelected,
      highlighted: isHighlighted,
      inBattle: inBattle,
      onTap: active.isInteractive ? () => onBoardTap(card.instanceId) : null,
      onInspect: () => unawaited(
        showCardInspectorDialog(
          context,
          definition: def,
          resourceLabel: catalog.manifest.resourceLabel,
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
            resourceLabel: catalog.manifest.resourceLabel,
            instance: card,
            effectivePower: power,
            effectiveCost: cost,
            grantedKeywords: grantedKeywords,
            width: metrics.cardWidth,
            slotWidth: metrics.slotWidth,
            child: tile,
          )
        : tile;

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
    final projected = active.projectedState;
    if (projected.pendingPrompt != null) return .target;
    if (projected.battle?.step == .block) return .block;
    if (board.seat != projected.viewer.seat) return .target;
    return active.attachingEnergy ? .charge : .attack;
  }

  bool _isCardHighlighted(CardInstance card, TableLegalHints hints) {
    if (!active.isInteractive) return false;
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

class _ZoneStatsRow extends StatelessWidget {
  const _ZoneStatsRow({
    required this.handle,
    required this.board,
    required this.resourceLabel,
    required this.isActiveSeat,
    required this.showHiddenHand,
    required this.compact,
    this.collapsed = false,
    this.onToggleCollapse,
  });

  final String handle;
  final ProjectedPlayerBoard board;
  final String resourceLabel;
  final bool isActiveSeat;
  final bool showHiddenHand;
  final bool compact;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visibleBacks = board.handCount.clamp(0, 5);

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: .center,
      alignment: .spaceBetween,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: .center,
          children: [
            Text(
              handle,
              style: context.texts.name.copyWith(
                fontWeight: .w700,
                color: isActiveSeat ? colors.brand : colors.ink,
              ),
            ),
            if (showHiddenHand)
              Row(
                mainAxisSize: .min,
                spacing: 3,
                children: [
                  for (var i = 0; !compact && i < visibleBacks; i++)
                    const CardBackTile(width: 16, height: 22),
                  Text('Hand: ${board.handCount}', style: context.texts.small),
                ],
              ),
            if (onToggleCollapse != null)
              Semantics(
                identifier: 'corsair_toggle_opponent_board',
                child: RealmIconButton(
                  key: const ValueKey('corsair_toggle_opponent_board'),
                  tooltip: collapsed
                      ? 'Expand opponent zone'
                      : 'Collapse opponent zone',
                  icon: Icon(
                    collapsed ? RealmIcons.chevronDown : RealmIcons.chevronUp,
                  ),
                  onPressed: onToggleCollapse,
                ),
              ),
          ],
        ),
        EnergyTokens(board: board, label: resourceLabel, compact: compact),
      ],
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
    final scale = (widget.width / 68).clamp(1.0, 1.6);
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
                'Life',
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
                  fontSize: 24,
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
    required this.onToggleMultiTarget,
    required this.onConfirmMultiTargets,
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;
  final List<String> pendingMultiTargets;
  final void Function(String instanceId, int maxTargets) onToggleMultiTarget;
  final VoidCallback onConfirmMultiTargets;

  @override
  Widget build(BuildContext context) {
    final projected = active.projectedState;
    final colors = context.colors;

    if (projected.isGameOver) {
      final winnerHandle = projected.winner == null
          ? 'Draw'
          : active.handleOf(projected.winner!);
      final reason = switch (projected.endReason) {
        .zeroLifeDamage => 'Zero Life Damage',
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
        onToggleMultiTarget: onToggleMultiTarget,
        onConfirmMultiTargets: onConfirmMultiTargets,
      );
    }

    if (projected.battle case final battle?) {
      return _BattleBanner(active: active, battle: battle, catalog: catalog);
    }

    final resourceLabel = catalog.manifest.resourceLabel;
    final hint = switch (active.mode) {
      .replay =>
        'Replay Mode · Step ${active.replayStep ?? 0} of '
            '${active.replayTotalSteps ?? 0}',
      _ when active.attachingEnergy =>
        'Tap your Leader or a Character to attach +1 $resourceLabel.',
      _ when active.selectedAttackerInstanceId != null => _selectedBoardHint(
        active,
        catalog,
      ),
      _ when active.isViewerMainPhase =>
        'Your Main Phase — tap a hand card to play, attach $resourceLabel, '
            'or tap a ready card to attack.',
      _ => 'Waiting on ${active.handleOf(projected.activePlayer)}...',
    };

    return _BannerCard(
      key: const ValueKey('corsair_center_hint_banner'),
      background: colors.raised,
      foreground: colors.ink,
      child: Text(
        hint,
        style: (compact ? context.texts.small : context.texts.body).copyWith(
          color: colors.ink,
        ),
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
                    'Triggers (${triggers.length})',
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
                        ? 'Hidden trigger'
                        : '${catalog[t.sourceCardId!]?.name ?? t.sourceCardId!} · ${_abilityTriggerLabel(t.trigger)}';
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

String _abilityTriggerLabel(AbilityTrigger trigger) => switch (trigger) {
  .onPlay => 'On Play',
  .whenAttacking => 'When Attacking',
  .onBlock => 'On Block',
  .onKO => 'On KO',
  .activateMain => 'Activate Main',
  .counter => 'Counter',
  .lifeTrigger => 'Life Trigger',
  .endOfTurn => 'End of Turn',
  .yourTurnAura => 'Aura',
};

class _PromptBanner extends StatelessWidget {
  const _PromptBanner({
    required this.active,
    required this.prompt,
    required this.catalog,
    required this.pendingMultiTargets,
    required this.onToggleMultiTarget,
    required this.onConfirmMultiTargets,
  });

  final TableActive active;
  final ProjectedPrompt prompt;
  final CardCatalog catalog;
  final List<String> pendingMultiTargets;
  final void Function(String instanceId, int maxTargets) onToggleMultiTarget;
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
        ChooseTurnOrderPrompt() => Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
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
        MulliganPrompt() => Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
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
        LifeTriggerPrompt(:final lifeCard) => _LifeTriggerPromptBody(
          lifeCard: lifeCard,
          catalog: catalog,
        ),
        final SelectTargetsPrompt targetPrompt => _SelectTargetsPromptBody(
          active: active,
          prompt: targetPrompt,
          catalog: catalog,
          pendingMultiTargets: pendingMultiTargets,
          onToggleMultiTarget: onToggleMultiTarget,
          onConfirmMultiTargets: onConfirmMultiTargets,
        ),
        final SelectFromRevealedPrompt revealedPrompt =>
          _SelectRevealedPromptBody(prompt: revealedPrompt, catalog: catalog),
      },
    );
  }
}

class _PromptHeader extends StatelessWidget {
  const _PromptHeader({
    required this.title,
    required this.instructions,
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

class _LifeTriggerPromptBody extends StatelessWidget {
  const _LifeTriggerPromptBody({required this.lifeCard, required this.catalog});

  final CardInstance lifeCard;
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final def = catalog.require(lifeCard.cardId);
    final cubit = context.read<TableCubit>();
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        _PromptHeader(
          title: 'Life [Trigger] — ${def.name}',
          instructions: def.triggerText.isNotEmpty
              ? def.triggerText
              : "Activate this card's trigger effect or add it to your hand.",
        ),
        Wrap(
          alignment: .center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Semantics(
              identifier: 'corsair_activate_trigger',
              child: RealmButton(
                key: const ValueKey('corsair_activate_trigger'),
                onPressed: () => unawaited(
                  cubit.submitAction(
                    const ResolveLifeTriggerAction(activateTrigger: true),
                  ),
                ),
                child: const Text('Activate [Trigger]'),
              ),
            ),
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
          ],
        ),
      ],
    );
  }
}

class _SelectTargetsPromptBody extends StatelessWidget {
  const _SelectTargetsPromptBody({
    required this.active,
    required this.prompt,
    required this.catalog,
    required this.pendingMultiTargets,
    required this.onToggleMultiTarget,
    required this.onConfirmMultiTargets,
  });

  final TableActive active;
  final SelectTargetsPrompt prompt;
  final CardCatalog catalog;
  final List<String> pendingMultiTargets;
  final void Function(String instanceId, int maxTargets) onToggleMultiTarget;
  final VoidCallback onConfirmMultiTargets;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final multiSelect = prompt.maxTargets > 1;
    final chosen = pendingMultiTargets.length;
    final canConfirm = chosen >= prompt.minTargets;
    final reqLabel = prompt.minTargets == prompt.maxTargets
        ? '${prompt.minTargets}'
        : '${prompt.minTargets}–${prompt.maxTargets}';

    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        _PromptHeader(
          title: 'Target Selection',
          targetCountLabel: 'Chosen: $chosen / $reqLabel',
          instructions: multiSelect
              ? 'Tap highlighted board cards or buttons below, then confirm.'
              : 'Tap a highlighted board card or choose a target below.',
        ),
        Wrap(
          alignment: .center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final candidateId in prompt.candidateInstanceIds)
              _TargetCandidateButton(
                active: active,
                catalog: catalog,
                candidateId: candidateId,
                selected: pendingMultiTargets.contains(candidateId),
                onPressed: () {
                  if (multiSelect) {
                    onToggleMultiTarget(candidateId, prompt.maxTargets);
                  } else {
                    unawaited(
                      cubit.submitAction(
                        SelectTargetsAction(targetInstanceIds: [candidateId]),
                      ),
                    );
                  }
                },
              ),
            if (multiSelect)
              RealmButton(
                key: const ValueKey('corsair_confirm_targets'),
                onPressed: canConfirm ? onConfirmMultiTargets : null,
                child: Text('Confirm ($chosen/$reqLabel)'),
              ),
            if (prompt.minTargets == 0)
              RealmButton.outline(
                key: const ValueKey('corsair_skip_targets'),
                onPressed: () => unawaited(
                  cubit.submitAction(
                    SelectTargetsAction(targetInstanceIds: const []),
                  ),
                ),
                child: const Text('Skip'),
              ),
          ],
        ),
      ],
    );
  }
}

class _TargetCandidateButton extends StatelessWidget {
  const _TargetCandidateButton({
    required this.active,
    required this.catalog,
    required this.candidateId,
    required this.selected,
    required this.onPressed,
  });

  final TableActive active;
  final CardCatalog catalog;
  final String candidateId;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final found = active.projectedState.findInPlay(candidateId);
    final label = found == null
        ? candidateId
        : catalog.require(found.$2.cardId).name;
    return selected
        ? RealmButton(
            key: ValueKey('corsair_target_$candidateId'),
            onPressed: onPressed,
            child: Text(label),
          )
        : RealmButton.outline(
            key: ValueKey('corsair_target_$candidateId'),
            onPressed: onPressed,
            child: Text(label),
          );
  }
}

class _SelectRevealedPromptBody extends StatelessWidget {
  const _SelectRevealedPromptBody({
    required this.prompt,
    required this.catalog,
  });

  final SelectFromRevealedPrompt prompt;
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        const _PromptHeader(
          title: 'Revealed Cards',
          instructions:
              'Pick an eligible highlighted card below, or choose Take None.',
        ),
        SingleChildScrollView(
          scrollDirection: .horizontal,
          child: Row(
            spacing: 8,
            children: [
              for (final card in prompt.revealedCards)
                BoardCardTile(
                  key: ValueKey('corsair_revealed_${card.instanceId}'),
                  definition: catalog.require(card.cardId),
                  resourceLabel: catalog.manifest.resourceLabel,
                  instance: card,
                  compact: true,
                  highlighted: prompt.eligibleInstanceIds.contains(
                    card.instanceId,
                  ),
                  onTap: prompt.eligibleInstanceIds.contains(card.instanceId)
                      ? () => unawaited(
                          cubit.submitAction(
                            SelectRevealedCardAction(
                              chosenInstanceId: card.instanceId,
                            ),
                          ),
                        )
                      : null,
                ),
            ],
          ),
        ),
        Align(
          child: RealmButton.outline(
            key: const ValueKey('corsair_take_none'),
            onPressed: () =>
                unawaited(cubit.submitAction(const SelectRevealedCardAction())),
            child: const Text('Take None'),
          ),
        ),
      ],
    );
  }
}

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
    final attackerName = attackerDef?.name ?? 'Attacker';
    final targetName = targetDef?.name ?? 'Defender';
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
        ...projected.grantedKeywordsFor(attackerFound.$2.instanceId),
    };
    final attackerCombatKeywords = [
      for (final keyword in const <CardKeyword>[
        .doubleAttack,
        .banish,
        .evasive,
      ])
        if (attackerKeywords.contains(keyword)) keyword,
    ];
    final isEvasiveAttack = attackerKeywords.contains(CardKeyword.evasive);

    final defenderBoard = projected.boardOf(battle.defenderSeat);
    final isLethalAttack =
        targetDef?.type == .leader && defenderBoard.life.isEmpty;
    final blockers = isEvasiveAttack
        ? const <CardInstance>[]
        : [
            for (final character in defenderBoard.characters)
              if (!character.rested &&
                  character.instanceId != battle.targetInstanceId &&
                  (catalog.require(character.cardId).hasKeyword(.blocker) ||
                      projected
                          .grantedKeywordsFor(character.instanceId)
                          .contains(CardKeyword.blocker)))
                character,
          ];

    final isDefending = defenderPower > attackerPower;
    final powerGap = attackerPower - defenderPower;
    final neededCounter = powerGap % 1000 == 0 ? powerGap + 1000 : powerGap + 1;
    final outcomeLabel = isDefending
        ? 'Defending (+${defenderPower - attackerPower})'
        : 'Need +$neededCounter to defend';

    return _BannerCard(
      key: const ValueKey('corsair_battle_banner'),
      background: colors.dangerSoft,
      foreground: colors.onDangerSoft,
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          Wrap(
            alignment: .center,
            crossAxisAlignment: .center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '$attackerName ($attackerPower) vs $targetName ($defenderPower)',
                style: context.texts.name.copyWith(
                  color: colors.onDangerSoft,
                  fontWeight: .w700,
                ),
                textAlign: .center,
              ),
              _HeaderBadge(
                label: 'Step: ${battle.step.name.toUpperCase()}',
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
                  label: '+${battle.counterPowerBonus} Counter',
                  background: colors.emberSoft,
                  foreground: colors.onEmberSoft,
                ),
              for (final keyword in attackerCombatKeywords)
                _HeaderBadge(
                  key: ValueKey('corsair_battle_kw_${keyword.name}'),
                  label: cardKeywordLabel(keyword),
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
                for (final blocker in blockers)
                  Semantics(
                    identifier: 'corsair_block_${blocker.instanceId}',
                    child: RealmButton.soft(
                      key: ValueKey('corsair_block_${blocker.instanceId}'),
                      onPressed: () => unawaited(
                        cubit.submitAction(
                          DeclareBlockerAction(
                            blockerInstanceId: blocker.instanceId,
                          ),
                        ),
                      ),
                      child: Text(
                        'Block: ${catalog.require(blocker.cardId).name} '
                        '(${projected.effectivePower(battle.defenderSeat, blocker, catalog)})',
                      ),
                    ),
                  ),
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
                  'Tap a Counter card in hand or pass:',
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
                    child: const Text('Pass Counter'),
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: foreground),
        child: child,
      ),
    ),
  );
}

class _PlayerHandAndControlsDock extends StatelessWidget {
  const _PlayerHandAndControlsDock({
    required this.active,
    required this.catalog,
    required this.compact,
    required this.metrics,
    required this.handSheetExpanded,
    required this.onToggleHandSheet,
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;
  final TableMetrics metrics;
  final bool handSheetExpanded;
  final VoidCallback onToggleHandSheet;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cubit = context.read<TableCubit>();
    final projected = active.projectedState;
    final resourceLabel = catalog.manifest.resourceLabel;
    final visibleHand = active.bottomBoard.visibleHand;
    final selectedHandCard = _findSelectedHand(visibleHand);
    final selectedHandDef = selectedHandCard == null
        ? null
        : catalog.require(selectedHandCard.cardId);
    final isCounterWindow =
        active.isViewerDefending && projected.battle?.step == .counter;
    final selectedBoardCard = _findSelectedBoardCard();
    final selectedBoardDef = selectedBoardCard == null
        ? null
        : catalog.require(selectedBoardCard.cardId);
    final selectedBoardAbilities = selectedBoardDef == null
        ? const <CardAbility>[]
        : selectedBoardDef.abilitiesFor(.activateMain);
    final showHandCards =
        visibleHand != null && (!compact || handSheetExpanded);

    return ColoredBox(
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.line)),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 8 : 16,
            8,
            compact ? 8 : 16,
            8,
          ),
          child: _DockLayout(
            compact: compact,
            children: [
              if (showHandCards)
                SizedBox(
                  key: compact ? const ValueKey('corsair_hand_sheet') : null,
                  height: visibleHand.isEmpty
                      ? null
                      : BoardCardTile.heightFor(metrics.handCardWidth) + 6,
                  child: visibleHand.isEmpty
                      ? Center(
                          child: Text(
                            'Hand is empty',
                            style: context.texts.small.copyWith(
                              color: colors.inkSoft,
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(3),
                          scrollDirection: .horizontal,
                          itemCount: visibleHand.length,
                          separatorBuilder: (_, _) =>
                              SizedBox(width: compact ? 6 : 8),
                          itemBuilder: (context, index) {
                            final card = visibleHand[index];
                            final def = catalog.require(card.cardId);
                            final cost = projected.effectiveCost(card, catalog);
                            final hints = _resolveHints(active, catalog);
                            final canPlay =
                                active.isViewerMainPhase &&
                                hints.playableHandIds.contains(card.instanceId);
                            final canCounter =
                                isCounterWindow &&
                                hints.counterHandIds.contains(card.instanceId);
                            final tile = BoardCardTile(
                              key: ValueKey('corsair_hand_${card.instanceId}'),
                              definition: def,
                              resourceLabel: resourceLabel,
                              instance: card,
                              effectiveCost: cost,
                              width: metrics.handCardWidth,
                              cue: canCounter ? .counter : .play,
                              selected:
                                  active.selectedHandInstanceId ==
                                  card.instanceId,
                              highlighted: canCounter || canPlay,
                              onTap: active.isInteractive
                                  ? () => cubit.selectHandCard(card.instanceId)
                                  : null,
                              onInspect: () => unawaited(
                                showCardInspectorDialog(
                                  context,
                                  definition: def,
                                  resourceLabel: resourceLabel,
                                  instance: card,
                                  effectiveCost: cost,
                                ),
                              ),
                            );
                            if (!canPlay) return tile;
                            return _draggableCard(
                              data: HandCardDrag(
                                instanceId: card.instanceId,
                                type: def.type,
                              ),
                              definition: def,
                              resourceLabel: resourceLabel,
                              instance: card,
                              effectiveCost: cost,
                              width: metrics.handCardWidth,
                              child: tile,
                            );
                          },
                        ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: compact ? .spaceBetween : .end,
                crossAxisAlignment: .center,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (compact && visibleHand != null)
                        Semantics(
                          identifier: 'corsair_hand_sheet_toggle',
                          child: handSheetExpanded
                              ? RealmButton.soft(
                                  key: const ValueKey(
                                    'corsair_hand_sheet_toggle',
                                  ),
                                  onPressed: onToggleHandSheet,
                                  icon: const Icon(RealmIcons.chevronDown),
                                  child: Text(
                                    'Hide Hand (${visibleHand.length})',
                                  ),
                                )
                              : RealmButton.outline(
                                  key: const ValueKey(
                                    'corsair_hand_sheet_toggle',
                                  ),
                                  onPressed: onToggleHandSheet,
                                  icon: const Icon(RealmIcons.chevronUp),
                                  child: Text(
                                    isCounterWindow
                                        ? 'Hand (${visibleHand.length}) · Counter'
                                        : 'Hand (${visibleHand.length})',
                                  ),
                                ),
                        ),
                      if (selectedHandCard != null && selectedHandDef != null)
                        if (isCounterWindow)
                          Semantics(
                            identifier: 'corsair_play_counter',
                            child: RealmButton.soft(
                              key: const ValueKey('corsair_play_counter'),
                              onPressed: () =>
                                  unawaited(cubit.playSelectedCard()),
                              child: Text(
                                selectedHandDef.counter > 0
                                    ? 'Counter (+${selectedHandDef.counter})'
                                    : 'Play Counter Event',
                              ),
                            ),
                          )
                        else if (active.isViewerMainPhase)
                          Semantics(
                            identifier: 'corsair_play_card',
                            child: RealmButton.soft(
                              key: const ValueKey('corsair_play_card'),
                              onPressed: () => unawaited(
                                _playSelected(context, selectedHandDef),
                              ),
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
                              resourceLabel: resourceLabel,
                              instance: selectedHandCard,
                              effectiveCost: projected.effectiveCost(
                                selectedHandCard,
                                catalog,
                              ),
                            ),
                          ),
                          child: const Text('Inspect'),
                        ),
                      if (selectedBoardCard != null &&
                          selectedBoardDef != null) ...[
                        if (active.isViewerMainPhase)
                          for (final ability in selectedBoardAbilities)
                            _buildBoardActivateButton(
                              cubit: cubit,
                              projected: projected,
                              card: selectedBoardCard,
                              ability: ability,
                              resourceLabel: resourceLabel,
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
                                  : projected.effectiveCost(
                                      selectedBoardCard,
                                      catalog,
                                    );
                              final boardGranted = projected.grantedKeywordsFor(
                                selectedBoardCard.instanceId,
                              );
                              final canActivate =
                                  active.isViewerMainPhase &&
                                  selectedBoardAbilities.any(
                                    (ability) => _canActivateMainAbility(
                                      state: projected,
                                      owner: active.bottomSeat,
                                      card: selectedBoardCard,
                                      ability: ability,
                                      catalog: catalog,
                                    ),
                                  );
                              unawaited(
                                showCardInspectorDialog(
                                  context,
                                  definition: selectedBoardDef,
                                  resourceLabel: resourceLabel,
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
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Semantics(
                        identifier: 'corsair_attach_energy',
                        child: active.attachingEnergy
                            ? RealmButton.soft(
                                key: const ValueKey('corsair_attach_energy'),
                                onPressed: cubit.toggleAttachEnergyMode,
                                child: Text('Cancel +1 $resourceLabel'),
                              )
                            : active.isViewerMainPhase &&
                                  active.bottomBoard.activeEnergy > 0
                            ? Draggable<TableDragPayload>(
                                data: const EnergyTokenDrag(),
                                feedback: RealmTag(
                                  tone: .brand,
                                  child: Text('+1 $resourceLabel'),
                                ),
                                child: RealmButton.outline(
                                  key: const ValueKey('corsair_attach_energy'),
                                  onPressed: cubit.toggleAttachEnergyMode,
                                  child: Text('+1 $resourceLabel'),
                                ),
                              )
                            : RealmButton.outline(
                                key: const ValueKey('corsair_attach_energy'),
                                onPressed: null,
                                child: Text('+1 $resourceLabel'),
                              ),
                      ),
                      Semantics(
                        identifier: 'corsair_end_turn',
                        child: RealmButton(
                          key: const ValueKey('corsair_end_turn'),
                          onPressed: active.isViewerMainPhase
                              ? () => unawaited(cubit.endTurn())
                              : null,
                          child: const Text('End Turn'),
                        ),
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

  Widget _buildBoardActivateButton({
    required TableCubit cubit,
    required ProjectedGameState projected,
    required CardInstance card,
    required CardAbility ability,
    required String resourceLabel,
  }) {
    final alreadyUsed =
        ability.oncePerTurn &&
        card.usedOncePerTurnAbilityIds.contains(ability.id);
    final canUse = _canActivateMainAbility(
      state: projected,
      owner: active.bottomSeat,
      card: card,
      ability: ability,
      catalog: catalog,
    );
    return Semantics(
      identifier: 'corsair_board_activate_${ability.id}',
      child: RealmButton.soft(
        key: ValueKey('corsair_board_activate_${ability.id}'),
        onPressed: canUse
            ? () =>
                  unawaited(cubit.activateAbility(card.instanceId, ability.id))
            : null,
        child: Text(
          _formatActivateMainLabel(
            ability,
            resourceLabel: resourceLabel,
            alreadyUsed: alreadyUsed,
          ),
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

  Future<void> _playSelected(BuildContext context, CardDefinition def) async {
    final cubit = context.read<TableCubit>();
    if (def.type == .character &&
        active.bottomBoard.characters.length >= maxCharactersInPlay) {
      final replaceId = await showReplaceCharacterDialog(
        context,
        characters: active.bottomBoard.characters,
        catalog: catalog,
      );
      if (replaceId == null) {
        return;
      }
      await cubit.playSelectedCard(trashCharacterInstanceId: replaceId);
      return;
    }
    await cubit.playSelectedCard();
  }
}

/// The hand above its buttons on a phone, and beside them on a wider screen.
class const _DockLayout({
  required final bool compact,
  required final List<Widget> children,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => compact
      ? Column(
          crossAxisAlignment: .stretch,
          mainAxisSize: .min,
          spacing: 6,
          children: children,
        )
      : Row(
          spacing: 16,
          children: [
            Expanded(
              child: children.length > 1
                  ? Center(child: children.first)
                  : const SizedBox.shrink(),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 270),
              child: children.last,
            ),
          ],
        );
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
                        resourceLabel: catalog.manifest.resourceLabel,
                        instance: card,
                        compact: compact,
                        onInspect: () => unawaited(
                          showCardInspectorDialog(
                            context,
                            definition: def,
                            resourceLabel: catalog.manifest.resourceLabel,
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
    record = ReplayRecord.fromJson(jsonMap);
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
            const Text('Paste a Replay JSON copied from a finished match.'),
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

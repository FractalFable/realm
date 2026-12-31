part of 'game_table_screen.dart';

/// The one thing that goes on with the match without a card: ending the turn,
/// or passing what was offered.
@immutable
class const _MainAction({
  required final String id,
  required final String label,
  required final IconData icon,
  required final VoidCallback? onPressed,

  /// What tells it from the same button for another question.
  final Object? about,

  /// Whether the match waits for it, or for a card instead.
  final bool isAnswer = false,
});

/// What the round button does now. There is always one, so that it is where the
/// player looks for it. With [isOnPanel], a panel has all answers.
_MainAction _mainActionOf(
  BuildContext context,
  TableActive active,
  CardCatalog catalog, {
  required bool isOnPanel,
}) {
  final cubit = context.read<TableCubit>();
  final state = active.projectedState;
  final question = switch (_askedOf(active)) {
    ConfirmAbilityPrompt(:final trigger, :final others) => (
      trigger.sourceInstanceId,
      trigger.abilityId,
      others.length,
    ),
    final SelectTargetsPrompt asked => (
      asked.sourceInstanceId,
      asked.abilityId,
      asked.remainingEffects.length,
    ),
    ChooseOptionPrompt(:final targetId, spots: _?) => targetId,
    _ => state.battle?.attackerInstanceId,
  };
  _MainAction pass(String id, String label, IconData icon, GameAction action) =>
      _MainAction(
        id: id,
        label: label,
        icon: icon,
        isAnswer: true,
        about: (question, state.pendingTriggers.length),
        onPressed: () => unawaited(cubit.submitAction(action)),
      );
  if (!isOnPanel) {
    final asked = _askedOf(active);
    if (asked is SelectTargetsPrompt && asked.minTargets == 0) {
      return pass(
        'corsair_skip_targets',
        'Skip',
        RealmIcons.skipForward,
        SelectTargetsAction(targetInstanceIds: const []),
      );
    }
    if (_placedIn(active) case final placed?) {
      return pass(
        'corsair_keep_spot',
        _keepSpot,
        RealmIcons.check,
        _keptSpot(placed),
      );
    }
    if (asked is ConfirmAbilityPrompt && asked.canRefuseAny) {
      final isOne = asked.others.isEmpty;
      return pass(
        'corsair_skip_ability',
        isOne ? 'Skip' : 'Skip All',
        RealmIcons.skipForward,
        isOne
            ? const ConfirmAbilityAction(use: false)
            : const ConfirmAbilityAction(use: false, all: true),
      );
    }
    if (active.isViewerDefending) {
      switch (active.projectedState.battle?.step) {
        case .block:
          return pass(
            'corsair_no_block',
            'No Block',
            RealmIcons.shieldSlash,
            const DeclareBlockerAction(),
          );
        case .counter:
          return pass(
            'corsair_pass_counter',
            'Pass ${catalog.words.counter}',
            RealmIcons.skipForward,
            const PassCounterStepAction(),
          );
        case .attack || .damage || null:
          break;
      }
    }
  }
  return _MainAction(
    id: 'corsair_end_turn',
    label: _endLabel(active, catalog),
    icon: RealmIcons.check,
    onPressed: active.isViewerMainPhase
        ? () => unawaited(cubit.endTurn())
        : null,
  );
}

/// The [action] as a round button with its name below. What it does changes with
/// the match, so it takes no press just after a change, or while the last one
/// has no answer: the second click of somebody who skips an ability must not end
/// their turn.
class const _RoundButton({
  required final _MainAction action,

  /// Why the match did not take the last action.
  required final String? refusal,

  /// What it is about, which gives it its color.
  required final _Tone tone,

  /// How far the burst around it reaches from its middle.
  required final double reach,
}) extends StatefulWidget {
  static const size = 72.0;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton>
    with TickerProviderStateMixin {
  late final _change = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    // It is not only for the eye.
    animationBehavior: .preserve,
    value: 1,
  );

  /// Runs from a press until the match answers. An answer that got lost does not
  /// block the button for longer than this.
  late final _wait = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
    animationBehavior: .preserve,
  );

  @override
  void didUpdateWidget(_RoundButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.action;
    final now = widget.action;
    if (before.id != now.id ||
        before.label != now.label ||
        before.about != now.about) {
      _change.forward(from: 0);
      _wait.stop();
    } else if (widget.refusal != null && oldWidget.refusal == null) {
      _wait.stop();
    }
  }

  @override
  void dispose() {
    _change.dispose();
    _wait.dispose();
    super.dispose();
  }

  void _press() {
    if (_change.isAnimating || _wait.isAnimating) return;
    _wait.forward(from: 0);
    widget.action.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final _MainAction(:id, :label, :icon, :onPressed, :isAnswer) =
        widget.action;
    final colors = context.colors;
    final isStill = MediaQuery.disableAnimationsOf(context);
    final (background, foreground) = onPressed == null
        ? (colors.sunken, colors.inkSoft)
        : isAnswer
        ? (widget.tone.ringIn(context), InkColors.ink)
        : (colors.brand, colors.onBrand);
    return Semantics(
      identifier: id,
      child: RealmPressable.builder(
        key: ValueKey(id),
        onPressed: onPressed == null ? null : _press,
        builder: (context, states) => Column(
          mainAxisSize: .min,
          spacing: 14,
          children: [
            AnimatedBuilder(
              animation: _change,
              builder: (_, child) => Transform.scale(
                scale: isStill
                    ? 1
                    : 0.8 + 0.2 * Curves.easeOutBack.transform(_change.value),
                child: child,
              ),
              child: CustomPaint(
                painter: onPressed == null
                    ? null
                    : InkBurst(reach: widget.reach),
                child: WaitingRing(
                  // A question has a ring of its own, or its card has.
                  isOn:
                      isAnswer &&
                      (widget.tone == .battle || widget.tone == .safe),
                  color: widget.tone.ringIn(context),
                  corners: .circular(_RoundButton.size / 2),
                  child: Container(
                    width: _RoundButton.size,
                    height: _RoundButton.size,
                    decoration: BoxDecoration(
                      shape: .circle,
                      color: background,
                      border: Border.all(color: InkColors.ink, width: 4),
                    ),
                    child: PressTint(
                      states: states,
                      corners: BorderRadius.circular(_RoundButton.size / 2),
                      child: Icon(icon, size: 34, color: foreground),
                    ),
                  ),
                ),
              ),
            ),
            InkPlate.right(
              accent: onPressed == null ? colors.lineStrong : background,
              child: Text(
                label,
                textAlign: .center,
                maxLines: 2,
                style: context.texts.label.copyWith(
                  color: onPressed == null ? colors.inkSoft : colors.ink,
                  fontWeight: .w700,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What is beside the cards on a wide page, on the mats themselves: the opponent
/// and the Energy on the left, the icons and the round button on the right. The
/// middle line says what is asked, and only then.
class const _TableEdges({
  required final TableActive active,
  required final CardCatalog catalog,
  required final _Status status,
  required final _TableIcons icons,
  required final bool isOnPanel,

  /// Whether the player already holds Energy, which says enough.
  required final bool isHolding,
  required final CardSort handSort,
  required final ValueChanged<CardSort> onSortHand,
  required final ValueChanged<String> onPlay,

  /// Where the player takes Energy from, if not with a button.
  required final Widget? pool,

  /// Takes all of the [pool] at once. `null` while there is nothing to take.
  required final VoidCallback? onTakeAll,

  /// Shows the treasures of both, and how many each of them has.
  required final VoidCallback? onOpenTreasures,
  required final Map<PlayerSeat, List<Treasure>> treasures,

  /// How wide each side is.
  required final double width,

  /// Where the two boards meet, and how high the line there is.
  required final double middle,
  required final double band,

  /// What the coach says, if the player has one.
  required final Widget? coach,

  /// How high that is. It can be a little more than the line has.
  required final double coachHeight,
  final VoidCallback? onBack,
  final int Function()? nowMs,
}) extends StatelessWidget {
  /// How wide each side is on a page that is [page] wide.
  /// A page of 1280 pixels keeps cards that two answers fit on.
  static double widthFor(double page) => (page * 0.075).clamp(108, 150);

  /// The room between the boards for a question.
  static const bandHeight = 56.0;

  /// As high as the paper that the question is on.
  static const _questionCardWidth = 34.0;

  /// Whether a line that is [width] wide has room for buttons with [labels]
  /// beside the question. Longer ones need a panel.
  static bool fitsOnLine(
    List<String> labels,
    double width, {
    required double textScale,
  }) =>
      labels.fold(420, (sum, label) => sum + 60 + label.length * 9) *
          textScale <=
      width;

  /// What a question leaves for each notice, whose button and a word of its text
  /// have to fit.
  static const _noticeLeast = 150.0;

  /// Whether a board is so low that all beside it has to be smaller.
  bool get _isTight => middle < 280;

  /// How far the burst around the button reaches.
  double get _burst => math.min(60, width / 2 + 2);

  /// Two rows of icons, or three with the one of the coach.
  double get _iconsHeight =>
      icons.onToggleCoach != null && icons.active.hasReactions ? 144 : 96;

  /// Larger text needs the wider column.
  static bool fits(double textScale) => textScale <= 1.3;

  Widget? _treasureCount(PlayerSeat seat) =>
      switch ((treasures[seat]?.length ?? 0, onOpenTreasures)) {
        (final count, final onOpen?) when count > 0 => TreasureCount(
          seat: seat,
          count: count,
          onOpen: onOpen,
        ),
        _ => null,
      };

  /// What the treasures of the opponent do, below the icons. `null` where only
  /// their number fits.
  Widget? _treasureList(BuildContext context) {
    final seat = active.topBoard.seat;
    final all = treasures[seat] ?? const <Treasure>[];
    final rows = TreasureList.narrowRowsFor(
      middle - _burst - _iconsHeight - 24,
      textScale: MediaQuery.textScalerOf(context).scale(10) / 10,
    );
    return switch (onOpenTreasures) {
      final onOpen? when TreasureList.fits(all, rows) => TreasureList(
        seat: seat,
        treasures: all,
        rows: rows,
        isNarrow: true,
        onOpen: onOpen,
      ),
      _ => null,
    };
  }

  Widget _player(BuildContext context, {required bool isBottom}) {
    final board = isBottom ? active.bottomBoard : active.topBoard;
    final handle = isBottom ? active.bottomHandle : active.topHandle;
    final hasPicture = _hasEnergyPicture(context, catalog);
    final count = EnergyCount(
      board: board,
      label: catalog.words.energy,
      isLarge: width > 120,
      // The same as the own pool, but small.
      picture: hasPicture
          ? _EnergyPicture(
              board: board,
              width: _isTight ? 44 : 60,
              hasRoom: !_isTight,
            )
          : null,
    );
    final energy = EffectAnchor(
      place: .energy(board.seat),
      child:
          (isBottom ? pool : null) ??
          (hasPicture ? count : InkPlate.tag(child: count)),
    );
    final name = _NamePlate(
      active: active,
      seat: board.seat,
      handle: handle,
      width: width,
    );
    return ReactionBubbleArea(
      seat: board.seat,
      handle: handle,
      reaction: active.emotes[board.seat],
      child: Column(
        mainAxisSize: .min,
        spacing: _isTight ? 5 : 10,
        children: [
          Align(alignment: .centerLeft, heightFactor: 1, child: name),
          if (board.visibleHand == null)
            EffectAnchor(
              place: .hand(board.seat),
              child: HandFan(
                count: board.handCount,
                isMine: isBottom,
                isSmall: _isTight,
              ),
            ),
          // On a low page, the pool gives up some of its room for its button.
          if (isBottom)
            Flexible(
              child: FittedBox(fit: .scaleDown, child: energy),
            )
          else
            FittedBox(fit: .scaleDown, child: energy),
          if (isBottom && pool == null && active.isPlaying)
            ?_giveButton(context, active, catalog, isInk: true),
          // Always there and as high, so that nothing moves.
          if (isBottom && pool != null)
            SizedBox(
              height: 48,
              child: FittedBox(
                fit: .scaleDown,
                child: _takeAllButton(onTakeAll),
              ),
            ),
          if (_treasureCount(board.seat) case final count?
              when isBottom || _treasureList(context) == null)
            FittedBox(
              fit: .scaleDown,
              child: InkPlate.tag(child: count),
            ),
        ],
      ),
    );
  }

  Widget _sortButton() {
    const icon = Icon(RealmIcons.arrowsDownUp);
    final options = [
      for (final sort in CardSort.values)
        RealmOption(
          key: ValueKey('corsair_hand_sort_${sort.name}'),
          identifier: 'corsair_hand_sort_${sort.name}',
          value: sort,
          child: Text(sort.labelIn(catalog.words, unsorted: 'As drawn')),
        ),
    ];
    return Semantics(
      identifier: 'corsair_hand_sort',
      child: handSort == .none
          ? RealmMenuButton<CardSort>(
              key: const ValueKey('corsair_hand_sort'),
              tooltip: 'Sort hand',
              icon: icon,
              selected: handSort,
              onSelected: onSortHand,
              options: options,
            )
          // It stays on, so it says how the hand is sorted.
          : RealmMenuButton<CardSort>.text(
              key: const ValueKey('corsair_hand_sort'),
              icon: icon,
              selected: handSort,
              onSelected: onSortHand,
              options: options,
              child: Text(
                handSort.labelIn(catalog.words, unsorted: ''),
                semanticsLabel:
                    'Hand sorted by '
                    '${handSort.labelIn(catalog.words, unsorted: '')}',
              ),
            ),
    );
  }

  /// What counts in a battle, on a piece of paper of its own.
  /// With [width], it is as wide with any text.
  Widget _inkBadge(BuildContext context, _HeaderBadge badge, {double? width}) {
    final (color, foreground) = switch (badge.key) {
      const ValueKey('corsair_battle_lethal_badge') => (
        InkColors.red,
        InkColors.white,
      ),
      const ValueKey('corsair_battle_outcome_badge') => (
        status.tone == .safe ? InkColors.green : InkColors.yellow,
        InkColors.ink,
      ),
      _ => (InkColors.white, InkColors.ink),
    };
    final style = context.texts.label.copyWith(
      color: foreground,
      fontWeight: .w700,
    );
    final text = Text(badge.label, style: style);
    return InkPlate.paper(
      key: badge.key,
      color: color,
      child: width == null
          ? text
          : SizedBox(
              width: width - InkPlate.paperPadding.horizontal,
              // Also as high, if a long text gets smaller.
              height: MediaQuery.textScalerOf(context)
                  .scale(style.fontSize! * style.height!),
              child: FittedBox(fit: .scaleDown, child: text),
            ),
    );
  }

  _SelectionActions get _chosen => _SelectionActions(
    active: active,
    catalog: catalog,
    onPlay: onPlay,
    hasCardButtons: true,
  );

  bool get _hasChosen => _chosen.handCard != null || _chosen.boardCard != null;

  /// The middle line of a battle, and while the opponent acts. The powers, what
  /// is needed, and the button to skip each have a place that depends only on
  /// the page. What comes and goes is before and after them, where it moves none
  /// of them.
  List<Widget> _fixedLine(
    BuildContext context,
    _LinePlaces places, {
    required bool hasBoxes,
  }) {
    const outcomeKey = ValueKey('corsair_battle_outcome_badge');
    const counterKey = ValueKey('corsair_battle_counter_badge');
    final badges = status.badges.whereType<_HeaderBadge>();
    final outcome = badges
        .where((badge) => badge.key == outcomeKey)
        .firstOrNull;
    // From the powers outwards: what a battle starts with, and then what comes
    // during it, whose number also grows away from them.
    final extras = [
      ...badges.where((badge) => badge.key == counterKey),
      ...badges.where(
        (badge) => badge.key != counterKey && badge.key != outcomeKey,
      ),
    ];
    final chosen = _chosen;
    final hasChosen = _hasChosen;
    final sides = status.powers;
    final caption = sides == null ? _caption(context) : null;
    Widget place(
      ({double left, double width}) at,
      Alignment alignment,
      Widget child, {
      double least = 0,
    }) => Positioned(
      left: at.left,
      width: at.width,
      top: 0,
      bottom: 0,
      child: FittedBox(
        fit: .scaleDown,
        alignment: alignment,
        // Up to this width, how large it is depends only on the page, and not
        // on how much there is.
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: least),
          child: Align(
            alignment: alignment,
            widthFactor: 1,
            heightFactor: 1,
            child: child,
          ),
        ),
      ),
    );
    return [
      if (hasBoxes && sides != null && extras.isNotEmpty)
        place(
          places.before,
          .centerRight,
          Row(
            spacing: _LinePlaces.gap,
            children: [for (final badge in extras) _inkBadge(context, badge)],
          ),
          least: _LinePlaces.extrasLeast,
        ),
      if (sides != null)
        place(
          places.words,
          .centerLeft,
          Row(
            key: status.key,
            spacing: _LinePlaces.gap,
            children: [
              BattlePlate(
                attack: sides.isTopAttacking ? sides.top : sides.bottom,
                defense: sides.isTopAttacking ? sides.bottom : sides.top,
                label: status.title,
              ),
              SizedBox(
                width: places.outcomeWidth,
                child: outcome == null
                    ? null
                    : _inkBadge(context, outcome, width: places.outcomeWidth),
              ),
            ],
          ),
        )
      else if (caption != null)
        place(
          places.words,
          .centerRight,
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: places.wordsWidth),
            child: caption,
          ),
        ),
      if (active.opponentActing)
        place(places.skip, .center, _skipButton(context)),
      if (sides != null && status.buttons.isNotEmpty || hasChosen)
        place(
          places.buttons,
          .centerLeft,
          Row(
            spacing: _LinePlaces.gap,
            children: [
              if (sides != null) ...status.buttons,
              if (hasChosen) chosen,
            ],
          ),
          least: _LinePlaces.buttonsLeast,
        ),
    ];
  }

  /// What is asked or chosen, with what can be done about it. `null` while
  /// there is nothing to say.
  Widget? _caption(BuildContext context) {
    final chosen = _chosen;
    final inHand = chosen.handCard;
    final hasChosen = inHand != null || chosen.boardCard != null;
    final isTurn = status.key == const ValueKey('corsair_turn_status');
    if (isTurn && !hasChosen && status.badges.isEmpty) return null;
    final colors = context.colors;
    // As the buttons on the card that asks.
    final look = switch (status.colors) {
      final colors? => CardButtonLook.of(colors),
      null => null,
    };
    final foreground = look?.ink ?? colors.ink;
    final texts = context.texts;
    final title = isTurn && inHand != null
        ? catalog.require(inHand.cardId).nameWithId
        : status.title;
    final small = texts.small.copyWith(color: foreground);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: InkPlate(
        isWaiting: status.isWaiting,
        fills: look?.fills,
        accent:
            look?.edge.withValues(alpha: 1) ??
            switch (status.tone) {
              .asked || .battle || .safe => status.tone.ringIn(context),
              .quiet || .own || .over => colors.brand,
            },
        child: Row(
          key: isTurn ? null : status.key,
          mainAxisSize: .min,
          spacing: 12,
          children: [
            if (status.card case final card?)
              _QuestionCard(
                card: card,
                words: catalog.words,
                width: _questionCardWidth,
              ),
            // Whose turn it is stands at the round button.
            if (!isTurn || inHand != null)
              Flexible(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    title,
                    key: const ValueKey('corsair_prompt_step_title'),
                    maxLines: 2,
                    overflow: .ellipsis,
                    style: texts.name.copyWith(color: foreground, height: 1.15),
                  ),
                ),
              ),
            if (status.count case final count?)
              Text(count, style: texts.name.copyWith(color: foreground)),
            if (status.note case final note?)
              Flexible(
                child: Text(
                  note,
                  key: const ValueKey('corsair_status_note'),
                  maxLines: 2,
                  overflow: .ellipsis,
                  style: small,
                ),
              ),
            ...status.badges,
            ...status.buttons,
            // While the opponent acts, it is behind the button to skip.
            if (hasChosen && !active.opponentActing) chosen,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      InkTheme(builder: (ink) => _build(ink, page: context));

  /// What is on the table has the colors of ink, at [context]. What has a place
  /// of its own has those of the [page].
  Widget _build(BuildContext context, {required BuildContext page}) {
    final asOnPage = InheritedTheme.capture(from: page, to: null).wrap;
    final small = context.texts.small.copyWith(color: context.colors.ink);
    final isOver = active.projectedState.isGameOver;
    final isTurn = status.key == const ValueKey('corsair_turn_status');
    final turn = Column(
      key: isTurn ? status.key : null,
      children: [
        if (isTurn)
          Semantics(
            liveRegion: true,
            child: Text(status.title, textAlign: .center, style: small),
          ),
        Text(
          'Turn ${active.projectedState.turnNumber} · '
          '${_phaseLabel(active.projectedState, catalog)}',
          textAlign: .center,
          style: small.copyWith(color: context.colors.inkSoft),
        ),
      ],
    );
    final isQuiet = isHolding || isOnPanel || status.key == _endingKey;
    final isFixed =
        !isQuiet && (status.powers != null || active.opponentActing);
    final caption = isQuiet || isFixed ? null : _caption(context);
    final list = _treasureList(context);
    final buttons = icons.build(context);
    // Below each other if they end above the button.
    final isColumn = list == null && 8 + buttons.length * 48 <= middle - _burst;
    // They share the line with the question, because cards are all around it.
    final notices = [
      if (active.reconnecting) const _ReconnectingBanner(),
      if (active.errorBanner case final message?)
        _ErrorBanner(
          message: message,
          isBrief: active.isErrorBrief,
          count: active.errorCount,
          maxLines: 2,
          onDismiss: context.read<TableCubit>().clearErrorBanner,
        ),
    ];
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          width: width - 6,
          child: Column(
            crossAxisAlignment: .start,
            spacing: _isTight ? 4 : 8,
            children: [
              if (_backButton(context, active, onBack) case final back?)
                InkPlate.back(child: back),
              _player(context, isBottom: false),
              if (_offlineChip(context, active, nowMs) case final chip?)
                FittedBox(fit: .scaleDown, child: chip),
            ],
          ),
        ),
        Positioned(
          left: 0,
          top: middle,
          height: middle,
          width: width - 6,
          child: Center(child: _player(context, isBottom: true)),
        ),
        Positioned(
          right: 0,
          top: 0,
          width: width,
          child: Column(
            crossAxisAlignment: .end,
            spacing: 12,
            children: [
              InkPlate.corner(
                accent: _accentOf(context, isMine: false),
                isNarrow: !isColumn,
                child: isColumn
                    ? Column(mainAxisSize: .min, children: buttons)
                    : Wrap(alignment: .end, children: buttons),
              ),
              if (list != null) InkPlate.tag(child: list),
            ],
          ),
        ),
        if (!isOver)
          Positioned(
            right: 4,
            top: middle - _RoundButton.size / 2,
            width: width - 8,
            child: Column(
              spacing: 4,
              children: [
                _RoundButton(
                  tone: status.tone,
                  reach: _burst,
                  refusal: active.errorBanner,
                  action: _mainActionOf(
                    context,
                    active,
                    catalog,
                    isOnPanel: isOnPanel,
                  ),
                ),
                InkPlate.tag(
                  child: Column(
                    children: [
                      turn,
                      ?_turnClock(active, nowMs, style: small),
                    ],
                  ),
                ),
                if (active.projectedState.pendingTriggers.isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      // The button to sort the hand stays free, too.
                      maxHeight: math.max(
                        48,
                        middle - _RoundButton.size / 2 - 100,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: _PendingTriggerQueueTray(
                        active: active,
                        catalog: catalog,
                        compact: true,
                        isNarrow: true,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Positioned(
          right: 4,
          bottom: 4,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width - 8),
            child: asOnPage(FittedBox(fit: .scaleDown, child: _sortButton())),
          ),
        ),
        if (isFixed || caption != null || notices.isNotEmpty || coach != null)
          Positioned(
            left: width,
            right: width,
            top: middle - band / 2,
            height: band,
            child: LayoutBuilder(
              builder: (_, box) {
                final places = _LinePlaces(
                  box.maxWidth,
                  textScale: MediaQuery.textScalerOf(context).scale(10) / 10,
                  hasCoach: coach != null,
                );
                final told = [
                  for (final notice in notices)
                    Flexible(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: asOnPage(notice),
                      ),
                    ),
                ];
                // A notice counts more than the coach where both do not fit.
                final hasCoach =
                    coach != null &&
                    (notices.isEmpty ||
                        !isFixed && (caption == null || box.maxWidth >= 1000));
                final start = places.start;
                // During a battle, a message is where the coach and the smaller
                // boxes are, until it goes away. So it covers no button of the
                // match, and moves nothing.
                final noticeWidth = places.start + places.before.width;
                final above = math.min(0, (band - coachHeight) / 2).toDouble();
                return Stack(
                  clipBehavior: .none,
                  children: [
                    if (hasCoach)
                      Positioned(
                        left: places.coach.left,
                        width: places.coach.width,
                        top: above,
                        bottom: above,
                        child: Center(child: asOnPage(coach!)),
                      ),
                    if (isFixed) ...[
                      ..._fixedLine(context, places, hasBoxes: told.isEmpty),
                      if (told.isNotEmpty)
                        Positioned(
                          left: 0,
                          width: noticeWidth,
                          top: 0,
                          bottom: 0,
                          child: FittedBox(
                            fit: .scaleDown,
                            alignment: .centerLeft,
                            child: SizedBox(
                              width: math.max(noticeWidth, _noticeLeast),
                              height: band,
                              child: Row(
                                spacing: 8,
                                // The next one is there as soon as the last one
                                // is dismissed, if both are too much.
                                children:
                                    noticeWidth < notices.length * _noticeLeast
                                    ? [told.last]
                                    : told,
                              ),
                            ),
                          ),
                        ),
                    ] else
                      Positioned(
                        left: hasCoach ? start : 0,
                        right: 0,
                        top: 0,
                        bottom: 0,
                        child: Row(
                          mainAxisAlignment: .center,
                          spacing: 8,
                          children: [
                            ...told,
                            if (caption != null)
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: math.max(
                                    0,
                                    box.maxWidth -
                                        (hasCoach ? start : 0) -
                                        notices.length * _noticeLeast,
                                  ),
                                ),
                                // Many buttons get smaller before anything is
                                // cut off.
                                child: FittedBox(
                                  fit: .scaleDown,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: math.max(box.maxWidth, 900),
                                    ),
                                    child: caption,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Where everything is on the middle line of a page. It depends only on the page
/// and on whether the player has a coach, never on what is shown, so that
/// nothing moves when something else comes, goes, or has a longer text.
@immutable
class const _LinePlaces(
  /// How wide the line is.
  final double width, {
  required final double textScale,
  required final bool hasCoach,
}) {
  static const gap = 14.0;

  /// The room for a counter and a word before the powers, and for the buttons
  /// behind them.
  static const extrasLeast = 240.0;
  static const buttonsLeast = 360.0;

  /// Wide enough for a need of five digits, and for the button to skip.
  double get outcomeWidth => 190 * math.max(1, textScale);
  double get _skipWidth => 84 * math.max(1, textScale);

  double get wordsWidth => BattlePlate.size.width + gap + outcomeWidth;
  double get _fixedWidth => wordsWidth + gap + _skipWidth;

  ({double left, double width}) get coach => (
    left: 0,
    width: ((width - _fixedWidth) * 0.4)
        .clamp(math.min(250.0, width * 0.28), 520.0)
        .toDouble(),
  );

  /// Where what is not the coach starts.
  double get start => hasCoach ? coach.width + 8 : 0;
  double get _room => width - start;

  /// What is kept free before and behind all that is fixed, which gets smaller
  /// for it on a narrow page. Before it, a message has to fit, unless it can
  /// have the room of the coach.
  double get _leastBefore => hasCoach
      ? _room * 0.08
      : math.min(_TableEdges._noticeLeast + gap, _room * 0.24);
  double get _leastAfter =>
      hasCoach ? _room * 0.08 : math.min(110, _room * 0.1);

  double get _scale => math.max(
    0,
    math.min(1, (_room - _leastBefore - _leastAfter) / _fixedWidth),
  );

  /// In the middle of the page, or of what the coach leaves, if that keeps
  /// enough free before it.
  double get _fixedLeft =>
      start + math.max(_leastBefore, (_room - _fixedWidth * _scale) / 2);

  /// The powers of a battle and what is needed, or what is asked.
  ({double left, double width}) get words =>
      (left: _fixedLeft, width: wordsWidth * _scale);

  ({double left, double width}) get skip => (
    left: _fixedLeft + (wordsWidth + gap) * _scale,
    width: _skipWidth * _scale,
  );

  /// Before all that is fixed, for the smaller boxes of a battle.
  ({double left, double width}) get before =>
      (left: start, width: math.max(0, _fixedLeft - gap - start));

  /// Behind all that is fixed.
  ({double left, double width}) get after {
    final left = _fixedLeft + _fixedWidth * _scale + gap;
    return (left: left, width: math.max(0, width - left));
  }

  /// For the buttons behind all that is fixed.
  ({double left, double width}) get buttons =>
      (left: after.left, width: math.min(buttonsLeast, after.width));
}

/// The color of a side: that of its mat, or else one of the app.
Color _accentOf(BuildContext context, {required bool isMine}) {
  final look = LookScope.of(context);
  return switch (look.side(isMine: isMine).mat) {
    DrawnDesign(:final color) when !look.isOneMat => color.accent,
    _ => isMine ? context.colors.brand : InkColors.coral,
  };
}

/// The name of a player on a piece of paper that comes in from the edge of the
/// page. Whoever has the turn has the bright one.
class const _NamePlate({
  required final TableActive active,
  required final PlayerSeat seat,
  required final String handle,

  /// How wide the column is that it is in.
  required final double width,

  /// Whether that column is on the right.
  final bool isRight = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hasTurn = active.projectedState.activePlayer == seat;
    final side = _accentOf(context, isMine: seat == active.bottomSeat);
    final accent = hasTurn ? InkColors.white : side;
    final color = hasTurn ? side : InkColors.ink;
    final name = NameWithCoach(
      active: active,
      seat: seat,
      name: _name(context, hasTurn: hasTurn),
    );
    return isRight
        ? InkPlate.right(accent: accent, color: color, child: name)
        : InkPlate.left(accent: accent, color: color, child: name);
  }

  /// The number of a card has a line of its own, so that the name of that card
  /// stays in one piece.
  Widget _name(BuildContext context, {required bool hasTurn}) {
    final color = hasTurn ? InkColors.ink : context.colors.ink;
    final style = context.texts.name.copyWith(color: color, height: 1.2);
    final parts = RegExp(r'^(.+) (\([^()]*\d[^()]*\))$').firstMatch(handle);
    if (parts == null) {
      return Text(
        handle,
        maxLines: 2,
        overflow: .ellipsis,
        textAlign: .center,
        style: style,
      );
    }
    return Semantics(
      label: handle,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: .min,
        children: [
          FittedBox(
            fit: .scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: width * (isRight ? 0.95 : 1.5),
              ),
              child: Text(
                parts[1]!,
                // Only on the right is there room for a second line.
                maxLines: isRight ? 2 : 1,
                textAlign: isRight ? .center : null,
                textWidthBasis: isRight ? .longestLine : null,
                overflow: .ellipsis,
                style: style,
              ),
            ),
          ),
          FittedBox(
            fit: .scaleDown,
            child: Text(
              parts[2]!,
              style: context.texts.small.copyWith(color: color, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether the Energy of a player is shown as a picture, and not with its name.
bool _hasEnergyPicture(BuildContext context, CardCatalog catalog) =>
    LookScope.of(context).energyGiving.hasPool && catalog.rules.uses(.attach);

/// The pool of the player of [board], with what is still active in it.
class const _EnergyPicture({
  required final ProjectedPlayerBoard board,
  required final double width,

  /// Whether it can be as high as it wants.
  required final bool hasRoom,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final look = LookScope.of(context).energyGiving;
    final attached = [
      board.leader,
      ...board.characters,
    ].fold(0, (sum, card) => sum + card.attachedEnergy);
    return SizedBox(
      width: width,
      height: width * energyPoolShapeOf(look, hasRoom: hasRoom),
      child: EffectAnchor(
        place: .energyArt(board.seat),
        child: EnergyPoolArt(
          look: look,
          count: board.activeEnergy,
          total: board.activeEnergy + board.restedEnergy + attached,
        ),
      ),
    );
  }
}

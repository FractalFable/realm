part of 'game_table_screen.dart';

/// Lets whoever only watches have the whole page for the cards, and the whole
/// screen where the app can have it.
mixin _WatchView on State<_ActivePlaymat> {
  WholeScreen? _screen;
  bool _isWatchView = false;

  /// Whether this table has asked for the screen, and has got it. A screen that
  /// was full before stays so.
  bool _hasAsked = false;
  bool _hasGot = false;

  /// Whether the pointer has not moved since the button was pressed. The card
  /// that came to lie below it was not asked for, and would hide the match.
  bool _isPointerParked = false;

  void _onPointerMove(PointerEvent _) {
    if (_isPointerParked) setState(() => _isPointerParked = false);
  }

  /// Whether only the cards are here, and what belongs to them.
  bool get _onlyCards => _isWatchView && !_isSeated(widget.active);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screen = WholeScreenScope.maybeOf(context);
    if (screen == _screen) return;
    _screen?.removeListener(_onScreen);
    _screen = screen?..addListener(_onScreen);
  }

  @override
  void didUpdateWidget(covariant _ActivePlaymat oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Whoever plays needs their buttons.
    if (_isWatchView && _isSeated(widget.active)) {
      _isWatchView = false;
      _giveBackSoon();
    }
  }

  @override
  void dispose() {
    _screen?.removeListener(_onScreen);
    _giveBackSoon();
    super.dispose();
  }

  /// The player has left it elsewhere.
  void _onScreen() {
    if (!_hasGot || (_screen?.isFilled ?? false)) return;
    _hasAsked = _hasGot = false;
    setState(() => _isWatchView = false);
  }

  void _toggleWatchView() {
    if (_isSeated(widget.active)) return;
    setState(() {
      _isWatchView = !_isWatchView;
      _isPointerParked = _isWatchView;
    });
    unawaited(_isWatchView ? _askForScreen() : _giveBack());
  }

  Future<void> _askForScreen() async {
    final screen = _screen;
    if (screen == null || screen.isFilled) return;
    _hasAsked = true;
    await screen.fill(isFilled: true);
    if (mounted && _hasAsked) _hasAsked = _hasGot = screen.isFilled;
  }

  Future<void> _giveBack() async {
    if (!_hasAsked) return;
    _hasAsked = _hasGot = false;
    await _screen?.fill(isFilled: false);
  }

  /// Others may listen to the screen, and cannot be built while this is.
  void _giveBackSoon() => scheduleMicrotask(() => unawaited(_giveBack()));
}

/// The button that begins or ends the view with only the cards.
class const _WatchViewButton({
  required final bool isOn,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final id = isOn ? 'corsair_watch_view_close' : 'corsair_watch_view';
    return Semantics(
      identifier: id,
      child: RealmIconButton(
        key: ValueKey(id),
        tooltip: isOn ? 'Show the controls (F)' : 'Full screen (F)',
        icon: Icon(isOn ? RealmIcons.cornersIn : RealmIcons.cornersOut),
        onPressed: onPressed,
      ),
    );
  }
}

/// Plays or pauses the replay [active].
class const _PlayPauseButton({required final TableActive active})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_replay_play_pause',
    child: RealmIconButton(
      key: const ValueKey('corsair_replay_play_pause'),
      tooltip: active.replayPlaying ? 'Pause Replay' : 'Play Replay',
      icon: Icon(active.replayPlaying ? RealmIcons.pause : RealmIcons.play),
      onPressed: (active.replayTotalSteps ?? 0) > 0 || active.replayGoesOn
          ? context.read<TableCubit>().toggleReplayAutoPlay
          : null,
    ),
  );
}

/// All that is left beside the cards for whoever only watches: who plays, what
/// the cards do not show, and one button at each end. It is a thin line above
/// or below the cards, or with [isColumn] half of a narrow column beside them.
class const _WatchEdge({
  required final TableActive active,
  required final CardCatalog catalog,
  required final bool isTop,
  required final bool isColumn,
  required final VoidCallback onClose,
  final int Function()? nowMs,
}) extends StatelessWidget {
  static const columnWidth = 112.0;
  static const lineHeight = 48.0;

  /// From how high half of the column is on there is room for pictures.
  static const _pictureHeight = 300.0;

  /// Whoever only watches taps no card, and would rather see all of them.
  static const minCardWidth = 40.0;

  @override
  Widget build(BuildContext context) => isColumn
      ? LayoutBuilder(
          builder: (context, box) => box.maxHeight < _pictureHeight
              ? _withText(context)
              // The pieces of paper are dark in each theme.
              : _around(InkTheme(builder: _withPictures)),
        )
      : _withText(context);

  /// As beside the cards of somebody who plays: the hand and the Energy can be
  /// read from further away than the cards.
  Widget _withPictures(BuildContext context) {
    final board = isTop ? active.topBoard : active.bottomBoard;
    final handle = active.handleOf(board.seat);
    const width = columnWidth - 12;
    final energy = EnergyCount(
      board: board,
      label: catalog.words.energy,
      isLarge: true,
      alignment: .center,
      picture: _hasEnergyPicture(context, catalog)
          ? _EnergyPicture(board: board, width: 92, hasRoom: true)
          : null,
    );
    final notes = [
      ?_result(context, board.seat),
      if (isTop) ...[
        if (_clock(context) case final clock?) InkPlate.tag(child: clock),
        ?_offlineChip(context, active, nowMs),
      ],
    ];
    return ReactionBubbleArea(
      seat: board.seat,
      handle: handle,
      reaction: active.emotes[board.seat],
      // Large text makes it higher than the page.
      child: FittedBox(
        fit: .scaleDown,
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: .min,
            spacing: 14,
            children: [
              Align(
                alignment: .centerRight,
                child: _NamePlate(
                  active: active,
                  seat: board.seat,
                  handle: handle,
                  width: width,
                  isRight: true,
                ),
              ),
              EffectAnchor(
                place: .hand(board.seat),
                child: HandFan(
                  count: board.handCount,
                  isMine: !isTop,
                  isLarge: true,
                ),
              ),
              EffectAnchor(
                place: .energy(board.seat),
                child: _hasEnergyPicture(context, catalog)
                    ? energy
                    : FittedBox(
                        fit: .scaleDown,
                        child: InkPlate.tag(child: energy),
                      ),
              ),
              for (final note in notes) FittedBox(fit: .scaleDown, child: note),
            ],
          ),
        ),
      ),
    );
  }

  /// Who has won, beside the one who has.
  Widget? _result(BuildContext context, PlayerSeat seat) {
    final ProjectedGameState(:isGameOver, :winner) = active.projectedState;
    if (!isGameOver || winner != null && winner != seat) return null;
    return _HeaderBadge(
      key: ValueKey('corsair_watch_result_${seat.name}'),
      label: winner == null ? 'Draw' : 'Winner',
      background: context.colors.leaf,
      foreground: context.colors.ground,
    );
  }

  Widget? _clock(BuildContext context) => _turnClock(
    active,
    nowMs,
    style: context.texts.small.copyWith(color: context.colors.ink),
    isBelowOpponent: true,
  );

  Widget _withText(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    final projected = active.projectedState;
    final board = isTop ? active.topBoard : active.bottomBoard;
    final handle = active.handleOf(board.seat);
    final name = NameWithCoach(
      active: active,
      seat: board.seat,
      name: Text(
        handle,
        style: texts.name.copyWith(
          color: projected.activePlayer == board.seat ? colors.brand : null,
        ),
      ),
    );
    final facts = [
      if (board.visibleHand == null || active.mode == .replay)
        EffectAnchor(
          place: .hand(board.seat),
          child: _HandCount(
            count: board.handCount,
            isMine: !isTop,
            isLarge: false,
          ),
        ),
      EffectAnchor(
        place: .energy(board.seat),
        child: EnergyCount(board: board, label: catalog.words.energy),
      ),
      ?_result(context, board.seat),
      if (isTop) ...[?_clock(context), ?_offlineChip(context, active, nowMs)],
    ];
    final player = ReactionBubbleArea(
      seat: board.seat,
      handle: handle,
      reaction: active.emotes[board.seat],
      child: FittedBox(
        fit: .scaleDown,
        child: isColumn
            ? SizedBox(
                width: columnWidth - 12,
                child: Column(
                  crossAxisAlignment: .start,
                  spacing: 6,
                  children: [
                    name,
                    for (final fact in facts)
                      FittedBox(fit: .scaleDown, child: fact),
                  ],
                ),
              )
            : Row(spacing: 10, children: [name, ...facts]),
      ),
    );
    return _around(player);
  }

  /// The [player] with the button of this end.
  Widget _around(Widget player) {
    final button = isTop
        ? _WatchViewButton(isOn: true, onPressed: onClose)
        : active.mode == .replay
        ? _PlayPauseButton(active: active)
        : null;
    final padded = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: isColumn
          ? Column(
              crossAxisAlignment: .stretch,
              spacing: 4,
              children: [
                if (isTop) Align(alignment: .centerRight, child: button),
                Expanded(
                  child: Align(
                    alignment: isTop ? .topLeft : .bottomLeft,
                    child: player,
                  ),
                ),
                if (!isTop && button != null)
                  Align(alignment: .centerRight, child: button),
              ],
            )
          : Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Align(alignment: .centerLeft, child: player),
                ),
                ?button,
              ],
            ),
    );
    return isColumn ? padded : SizedBox(height: lineHeight, child: padded);
  }
}

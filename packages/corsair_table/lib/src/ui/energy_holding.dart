part of 'game_table_screen.dart';

/// The Energy that the player has taken from the pool and carries to a card.
/// While there is some, the table is in the mode in which cards get Energy.
mixin _EnergyHolding on State<_ActivePlaymat> {
  /// How long the pool waits for the match before it is as it was.
  static const _patience = Duration(seconds: 2);

  final _pool = GlobalKey();

  /// Keeps a press on the pool alive while the bar around it is built anew.
  final _poolHome = GlobalKey();
  final _ground = GlobalKey();

  /// Where the pointer is on the page.
  final _pointer = ValueNotifier<HoldingPointer>((at: .zero, isTouch: false));

  /// How much is in the hand.
  int _held = 0;

  /// How much was given and has no answer of the match yet.
  int _sent = 0;

  /// The card that it was given to.
  String? _sentTo;
  Timer? _waiting;

  /// Whether the server still has to answer. A match on this device does it at
  /// once, or not at all. A second gift would then be one
  /// for a state that is over, and only bring an error.
  bool _isAwaited = false;

  /// The cards that can get it, and the one that the pointer is on.
  Set<String> _heldTargets = const {};
  String? _heldOver;

  /// The last Energy that has landed on a card.
  ({Key key, Rect place, int amount})? _burst;

  final _wheel = WheelNotches();

  /// The card that the player drags.
  TableDrag get _drag;

  bool _hasEdges(Size page);
  PlaymatPlan? _planOf(Size page);
  double _widthBesidesTable(Size page);

  EnergyGiving get _giving => LookScope.of(context).energyGiving;

  bool get _usesPool =>
      _giving.hasPool &&
      isSeated(widget.active) &&
      widget.catalog.rules.uses(.attach);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The settings can be changed during a match.
    if (_held == 0 || _giving.hasPool) return;
    _held = 0;
    final cubit = context.read<TableCubit>();
    // Not while the page is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cubit.clearSelection();
    });
  }

  @override
  void didUpdateWidget(covariant _ActivePlaymat oldWidget) {
    super.didUpdateWidget(oldWidget);
    final TableActive(:projectedState, :errorBanner, :attachingEnergy) =
        widget.active;
    if (!attachingEnergy) {
      _held = 0;
      _heldOver = null;
    }
    // Any state from the match is an answer, also the same one after the
    // connection was lost.
    if (!identical(projectedState, oldWidget.active.projectedState) ||
        errorBanner != null) {
      _waiting?.cancel();
      _isAwaited = false;
      _sent = 0;
    }
  }

  @override
  void dispose() {
    _waiting?.cancel();
    _pointer.dispose();
    super.dispose();
  }

  /// What the server has not confirmed yet. The card shows it already: its power
  /// would go back to the old one for as long as the answer takes.
  ({String id, int amount})? get _unanswered => switch (_sentTo) {
    final id? when _isAwaited && _sent > 0 => (id: id, amount: _sent),
    _ => null,
  };

  int get _inPool =>
      math.max(0, widget.active.bottomBoard.activeEnergy - _held - _sent);

  bool get _canTake =>
      !_isAwaited && widget.active.allows(.attach, widget.catalog);

  /// Whether the card below the mouse gets large. One that has just got Energy
  /// would cover the table, although nobody wanted to read it.
  bool get _canPreview =>
      !widget.active.attachingEnergy && _sent == 0 && _burst == null;

  /// Takes all that is left in the pool. `null` while there is nothing to take.
  VoidCallback? get _onTakeAll => _usesPool && _canTake && _inPool > 0
      ? () => _takeEnergy(all: true)
      : null;

  /// Takes one more from the pool, or [all] of it. Returns whether there may be
  /// another one.
  bool _takeEnergy({bool all = false}) {
    if (!_canTake) return false;
    if (_inPool == 0) {
      SoundScope.play(context, .refused);
      return false;
    }
    final cubit = context.read<TableCubit>();
    if (_held == 0) {
      // With a card that is already chosen, that one would open a gauge.
      cubit
        ..clearSelection()
        ..toggleAttachEnergyMode();
      if (cubit.state case TableActive(attachingEnergy: true)) {
        _heldTargets = hintsOf(widget.active, widget.catalog).energyTargetIds;
        _heldOver = null;
        if (_placeOf(_pool) case final pool?) {
          // Also for the key, with which the pointer can be anywhere.
          if (_pointer.value.at == .zero) {
            _pointer.value = (at: pool.center, isTouch: false);
          }
        }
      } else {
        return false;
      }
    }
    final before = _held;
    setState(() => _held += all ? _inPool : 1);
    // Many at once are heard as a few that get higher, up to the last one.
    final heard = math.min(_held - before, 5);
    for (var i = 0; i < heard; i++) {
      SoundScope.play(
        context,
        takeSoundOf(_giving),
        after: Duration(milliseconds: 45 * i),
        pitch: takePitchOf(_held - heard + 1 + i),
      );
    }
    return true;
  }

  /// The wheel over the pool, or over the own [card]: up takes one, and down
  /// puts one back. What it does not use is left to what scrolls around it.
  void _onWheel(PointerScrollEvent event, {String? card}) {
    if (event.scrollDelta.dy == 0) return;
    if (!LookScope.of(context).scrollsEnergy || !_usesPool || _drag.isHeld) {
      return;
    }
    if (_held == 0 && (event.scrollDelta.dy > 0 || !_canTake || _inPool == 0)) {
      return;
    }
    if (card != null) {
      // Not a Stage, for example.
      final targets = _held > 0
          ? _heldTargets
          : hintsOf(widget.active, widget.catalog).energyTargetIds;
      if (!targets.contains(card)) return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final notch = _wheel.count(event);
      if (notch == 0) return;
      // The mouse may not have moved since the page was opened.
      final at = _onGround(event.position & .zero).topLeft;
      _pointer.value = (at: at, isTouch: false);
      if (notch < 0) {
        _putOneBack();
      } else if (_inPool > 0 && _takeEnergy() && card != null) {
        // The card shows what comes of it at once, also without a move.
        setState(() => _heldOver = card);
      }
    });
  }

  void _putOneBack() {
    if (_held <= 1) return _putEnergyBack();
    SoundScope.play(context, takeSoundOf(_giving), pitch: takePitchOf(_held));
    setState(() => _held--);
  }

  void _putEnergyBack() {
    final count = math.min(_held, 5);
    for (var i = 0; i < count; i++) {
      SoundScope.play(
        context,
        takeSoundOf(_giving),
        after: Duration(milliseconds: 45 * i),
        pitch: takePitchOf(_held - i),
      );
    }
    setState(() => _held = 0);
    context.read<TableCubit>().clearSelection();
  }

  /// Gives all that is held to the card [id], if it can get it.
  void _giveHeld(String id) {
    if (_held == 0 || !_heldTargets.contains(id)) return;
    final amount = _held;
    SoundScope.play(context, .poolGive);
    final place = _cardRect(id);
    setState(() {
      _held = 0;
      _heldOver = null;
      if (place != null && !MediaQuery.disableAnimationsOf(context)) {
        _burst = (key: UniqueKey(), place: _onGround(place), amount: amount);
      }
    });
    _sendEnergy(id, amount);
  }

  /// Gives [amount] to the card [id], and waits for the match to say so. While
  /// the card shows it already, there is no second gift.
  void _sendEnergy(String id, int amount) {
    if (_unanswered != null) {
      SoundScope.play(context, .refused);
      return;
    }
    setState(() {
      _sent = amount;
      _sentTo = id;
      _isAwaited = widget.active.mode == .online;
    });
    _waiting?.cancel();
    _waiting = Timer(_patience, () => setState(() => _sent = 0));
    unawaited(
      context.read<TableCubit>().submitAction(
        AttachEnergyAction(targetInstanceId: id, amount: amount),
      ),
    );
  }

  /// Where a card is on the page. The table is below this widget.
  Rect? _cardRect(String id) => switch (_ground.currentContext) {
    final ground? => pageRectOf(ground, .card(id)),
    _ => null,
  };

  String? _cardAt(Offset page) {
    for (final id in _heldTargets) {
      if (_cardRect(id)?.contains(page) ?? false) return id;
    }
    return null;
  }

  void _point(PointerEvent event) {
    final wasTouch = _pointer.value.isTouch;
    final isTouch = event.kind == .touch;
    _pointer.value = (at: event.localPosition, isTouch: isTouch);
    // The card below it looks different for a finger.
    if (isTouch != wasTouch && _heldOver != null) setState(() {});
  }

  /// A finger that is gone points at nothing, so what it held waits at the pool.
  void _lift(PointerEvent event) {
    if (event.kind != .touch || _held == 0) return;
    if (_placeOf(_pool) case final pool?) {
      _pointer.value = (at: pool.center, isTouch: true);
    }
    if (_heldOver != null) setState(() => _heldOver = null);
  }

  void _follow(PointerEvent event) {
    _point(event);
    if (_held == 0) return;
    final over = _cardAt(event.position);
    if (over == _heldOver) return;
    setState(() => _heldOver = over);
    final card = over == null
        ? null
        : widget.active.projectedState.findInPlay(over)?.$2;
    if (card == null) return;
    // It can be heard that this is enough for something.
    final isEnough = energyStepsFor(
      widget.active,
      widget.catalog,
      card,
    ).take(_held).any((step) => step.isBreakpoint);
    SoundScope.play(context, .tap, pitch: isEnough ? 1.6 : 1);
  }

  Rect _onGround(Rect page) =>
      switch (_ground.currentContext?.findRenderObject()) {
        final RenderBox box => box.globalToLocal(page.topLeft) & page.size,
        _ => page,
      };

  /// Where the picture of the pool is on the page, without its number.
  Rect? _placeOf(GlobalKey key) =>
      switch (key.currentContext?.findRenderObject()) {
        final RenderBox box when box.hasSize => _onGround(
          // Where there is little room, it is drawn smaller than it is.
          Rect.fromPoints(
            box.localToGlobal(.zero),
            box.localToGlobal(box.size.bottomRight(.zero)),
          ),
        ),
        _ => null,
      };

  /// The page, and on top of it what the player holds.
  Widget _withHeldEnergy(Size size, List<Widget> page) => Listener(
    key: _ground,
    // Also where the page is empty, or the last card would still show it.
    behavior: .translucent,
    onPointerHover: _follow,
    onPointerMove: (event) {
      _follow(event);
      // The other button of the mouse, while the first one is still down.
      if (_held > 0 && event.buttons & kSecondaryMouseButton != 0) {
        _putEnergyBack();
      }
    },
    onPointerDown: (event) {
      _point(event);
      if (_held > 0 && event.buttons & kSecondaryMouseButton != 0) {
        _putEnergyBack();
      }
    },
    onPointerUp: _lift,
    onPointerCancel: _lift,
    child: Stack(
      children: [
        ...page,
        if (_burst case (:final key, :final place, :final amount)?)
          Positioned.fill(
            child: AboveTableEffects(
              child: EnergyBurst(
                key: key,
                place: place,
                amount: amount,
                onEnd: () => setState(() => _burst = null),
              ),
            ),
          ),
        if (_held > 0)
          Positioned.fill(
            child: AboveTableEffects(
              child: HeldEnergyLayer(
                look: _giving,
                count: _held,
                pointer: _pointer,
                pool: _placeOf(_pool),
                before: _held + _inPool,
                besides: _widthBesidesTable(size),
                isCards: _planOf(size) != null,
              ),
            ),
          ),
      ],
    ),
  );

  /// Where Energy is taken from on a page of the size [page], or `null` if
  /// there is a button instead.
  Widget? _energyPool(Size page) {
    if (!_usesPool) return null;
    final board = widget.active.bottomBoard;
    final plan = _planOf(page);
    Widget pool({required int count, required int total}) => EnergyPool(
      key: const ValueKey('corsair_energy_pool'),
      artKey: _pool,
      artPlace: .energyArt(board.seat),
      look: _giving,
      count: count,
      total: total,
      label: widget.catalog.words.energy,
      isUpright: _hasEdges(page),
      cards: plan == null
          ? null
          : EnergyRow(
              board: board,
              active: count,
              label: widget.catalog.words.energy,
            ),
      size: plan != null
          // The line that shows the focus is around it.
          ? Size(plan.energy.width - 4, plan.energy.height - 4)
          : _hasEdges(page)
          ? Size(
              TableEdges.widthFor(page.width) - 16,
              (TableEdges.widthFor(page.width) - 16) *
                  energyPoolShapeOf(_giving, hasRoom: page.height >= 900),
            )
          : TableMetrics.hasRail(page) && page.height >= 760
          ? energyPoolSize
          : const Size(72, 44),
      onTake: _canTake && (_held > 0 || _inPool > 0) ? _takeEnergy : null,
      onLetGo: (at) {
        if (_cardAt(at) case final id?) _giveHeld(id);
      },
      onWheel: _onWheel,
    );
    return KeyedSubtree(
      key: _poolHome,
      child: Builder(
        builder: (context) {
          final (:active, :total) = energySeen(context, board);
          // What is held or sent has left the pool.
          final gone = board.activeEnergy - _inPool;
          return pool(count: active - gone, total: total);
        },
      ),
    );
  }
}

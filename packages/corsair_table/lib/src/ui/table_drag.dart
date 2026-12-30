part of 'table_effects.dart';

/// A card that the player has picked up.
@immutable
class const HeldCard({
  required final String id,

  /// The cards that it may attack, or `null` for a card of the hand.
  final Set<String>? targets,

  /// The free places for a Character, if it is one of the hand.
  final Set<int> spots = const {},

  /// Where on the card it is held, as a part of its width and height.
  final Offset grip = const Offset(0.5, 0.5),

  /// Whether a finger holds it, which hides what is below.
  final bool isTouch = false,

  /// How wide a card in play is.
  final double widthInPlay = 0,

  /// What a card of the hand looks like while it is carried.
  final Widget? picture,
}) {
  /// How far above a finger the card is, as a part of its height, so that it can
  /// be seen.
  static const _aboveFinger = 0.4;

  bool get isAttack => targets != null;
}

enum _DragPhase {
  /// The player still holds it.
  held,

  /// It was let go on a place for it, and the match has not answered yet.
  dropped,

  /// It was let go anywhere else.
  goingBack,
}

/// What the player drags across the table: a card of the hand, which is
/// carried, or an attack, which is an arrow from a card that stays in place.
///
/// Tells its listeners what is held and where it would go, but not each move.
class TableDrag extends ChangeNotifier {
  /// How long a card waits for the match before it goes back.
  static const _patience = Duration(seconds: 2);

  _TableEffectsState? _table;
  HeldCard? _held;
  _DragPhase _phase = .held;
  Timer? _waiting;
  String? _aimedAt;
  int? _spot;
  bool _isOverTable = false;
  bool _isGone = false;

  /// Where the pointer is, as the table sees it.
  final _pointer = ValueNotifier(Offset.zero);

  /// Where the carried card was drawn last.
  Rect? _place;

  /// The card that is not in its place now, or that attacks.
  HeldCard? get held => _held;

  bool get isHeld => _held != null && _phase == .held;
  bool get _isDropped => _held != null && _phase == .dropped;

  /// The attack that is being aimed, or that waits for the match.
  HeldCard? get attack =>
      _phase == .goingBack || _held?.isAttack != true ? null : _held;

  /// The card of the hand that is about to be played.
  HeldCard? get play =>
      _phase == .goingBack || _held?.isAttack != false ? null : _held;

  /// The card that is attacked if the player lets go now.
  String? get aimedAt => _aimedAt;

  /// The place that the player has chosen for the Character, if any.
  int? get spot => _spot;

  /// Whether the card is played if the player lets go now.
  bool get isOverTable => _isOverTable;

  void pickUp(HeldCard card, Offset position) {
    _waiting?.cancel();
    _held = card;
    _phase = .held;
    _aimedAt = null;
    _spot = null;
    _isOverTable = false;
    _place = null;
    _pointer.value = _local(position);
    notifyListeners();
  }

  void moveTo(Offset position) {
    final held = _held;
    if (held == null || !isHeld) return;
    final pointer = _pointer.value = _local(position);
    final aimedAt = _targetAt(pointer, held);
    final isOverTable =
        !held.isAttack &&
        (_table?._rectOf(const .boards())?.contains(pointer) ?? false);
    final spot = isOverTable ? _spotAt(pointer, held) : null;
    if (aimedAt == _aimedAt && isOverTable == _isOverTable && spot == _spot) {
      return;
    }
    _aimedAt = aimedAt;
    _spot = spot;
    _isOverTable = isOverTable;
    notifyListeners();
  }

  /// Leaves the card where it is until the match has answered. One that is
  /// dragged again before that does no harm: the match takes an action only in
  /// the state in which it was chosen.
  void drop() {
    if (!isHeld) return;
    _phase = .dropped;
    _waiting = Timer(_patience, goBack);
    notifyListeners();
  }

  /// Puts the card back to where it was.
  void goBack() {
    if (_isGone || _held == null || _phase == .goingBack) return;
    _waiting?.cancel();
    _phase = .goingBack;
    _aimedAt = null;
    _spot = null;
    _isOverTable = false;
    notifyListeners();
  }

  void _clear() {
    if (_held == null) return;
    _waiting?.cancel();
    _held = null;
    _aimedAt = null;
    _spot = null;
    _isOverTable = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _isGone = true;
    _waiting?.cancel();
    _pointer.dispose();
    super.dispose();
  }

  Offset _local(Offset position) =>
      switch (_table?.context.findRenderObject()) {
        final RenderBox box => box.globalToLocal(position),
        _ => position,
      };

  /// The free place on which the carried card is, or the closest one beside it.
  int? _spotAt(Offset pointer, HeldCard held) {
    final above = held.isTouch
        ? held.widthInPlay * BoardCardTile.ratio * HeldCard._aboveFinger
        : 0.0;
    return _closest(
      held.spots,
      pointer - Offset(0, above),
      (spot) => _table?._rectOf(.spot(spot)),
    );
  }

  /// The closest target, also if the pointer is a little beside it.
  String? _targetAt(Offset pointer, HeldCard held) {
    final targets = held.targets;
    if (targets == null || (_rectOf(held.id)?.contains(pointer) ?? false)) {
      return null;
    }
    return _closest(targets, pointer, _rectOf);
  }

  /// Which of [all] is the closest to [point], if that is on it or a little
  /// beside it.
  static T? _closest<T>(
    Iterable<T> all,
    Offset point,
    Rect? Function(T) rectOf,
  ) {
    T? closest;
    var least = double.infinity;
    for (final one in all) {
      final rect = rectOf(one);
      if (rect == null) continue;
      if (!rect.inflate(rect.width * 0.3).contains(point)) continue;
      final distance = (rect.center - point).distance;
      if (distance < least) (closest, least) = (one, distance);
    }
    return closest;
  }

  Rect? _rectOf(String id) => _table?._rectOf(.card(id));

  /// The end of the arrow: the target, or the pointer while there is none.
  Rect? _goal() {
    if (_aimedAt case final id?) return _rectOf(id);
    final from = _rectOf(_held?.id ?? '');
    final pointer = _pointer.value;
    // On the attacker itself, nothing is aimed at yet.
    if (from == null || from.contains(pointer)) return null;
    return Rect.fromCenter(center: pointer, width: from.width, height: 0);
  }
}

/// Lets the player drag [child]. A mouse drags in all directions. A finger
/// that goes along the hand opens its cards, so there it has to go up or down.
class const DragSource({
  required final TableDrag drag,

  /// Whether a finger only drags up or down.
  required final bool isUpright,

  /// What is picked up, and where on it, as a part of its width and height.
  required final HeldCard Function(Offset grip, {required bool isTouch}) pick,

  /// Called when the player begins, before anything is held.
  required final VoidCallback onStart,

  /// Called when the player lets go.
  required final VoidCallback onEnd,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<DragSource> createState() => _DragSourceState();
}

class _DragSourceState extends State<DragSource> implements Drag {
  bool _isDragging = false;
  bool _isTouch = false;

  /// Which pointer drags or is about to, and where it is. The first update of
  /// a drag only tells where it began, which a quick one never corrects.
  int? _pointer;
  Offset _at = Offset.zero;

  Drag? _start(Offset position) {
    if (widget.drag.isHeld) return null;
    final box = context.findRenderObject()! as RenderBox;
    final at = box.globalToLocal(position);
    _isDragging = true;
    widget.onStart();
    widget.drag.pickUp(
      widget.pick(
        Offset(at.dx / box.size.width, at.dy / box.size.height),
        isTouch: _isTouch,
      ),
      position,
    );
    return this;
  }

  @override
  void update(DragUpdateDetails details) {
    if (_isDragging) widget.drag.moveTo(_at);
  }

  @override
  void end(DragEndDetails details) {
    if (!_isDragging) return;
    _isDragging = false;
    // Escape has put it back already.
    if (widget.drag.isHeld) widget.onEnd();
  }

  @override
  void cancel() {
    if (!_isDragging) return;
    _isDragging = false;
    if (widget.drag.isHeld) widget.drag.goBack();
  }

  @override
  void dispose() {
    // The turn can end while a card is held.
    if (_isDragging) {
      final drag = widget.drag;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (drag.isHeld) drag.goBack();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (_isDragging) return;
      _pointer = event.pointer;
      _at = event.position;
      _isTouch = event.kind != .mouse;
    },
    onPointerMove: (event) {
      if (event.pointer == _pointer) _at = event.position;
    },
    child: RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _CardDragRecognizer:
            GestureRecognizerFactoryWithHandlers<_CardDragRecognizer>(
              _CardDragRecognizer.new,
              (recognizer) => recognizer
                ..isUpright = widget.isUpright
                ..onStart = _start,
            ),
      },
      child: widget.child,
    ),
  );
}

class _CardDragRecognizer extends MultiDragGestureRecognizer {
  new() : super(debugOwner: null);

  bool isUpright = false;

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _CardDragPointer(
        event.position,
        event.kind,
        gestureSettings,
        isUpright: isUpright,
      );

  @override
  String get debugDescription => 'card drag';
}

class _CardDragPointer(
  super.initialPosition,
  super.kind,
  super.gestureSettings, {
  required final bool isUpright,
}) extends MultiDragPointerState {
  /// A hand that shakes a little on the button of the mouse still clicks.
  static const _mouseSlop = 6.0;

  @override
  void checkForResolutionAfterMove() {
    final way = pendingDelta!;
    final isFarEnough = kind == .mouse
        ? way.distance > _mouseSlop
        : (isUpright ? way.dy.abs() : way.distance) >
              computeHitSlop(kind, gestureSettings);
    if (isFarEnough) resolve(.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}

/// Draws what is dragged, on top of everything on the table.
class const _DragLayer({required final TableDrag drag}) extends StatefulWidget {
  @override
  State<_DragLayer> createState() => _DragLayerState();
}

class _DragLayerState extends State<_DragLayer> with TickerProviderStateMixin {
  /// From the size in the hand to the size in play.
  late final _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
  );
  late final _return =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addStatusListener((status) {
        if (status.isCompleted) widget.drag._clear();
      });

  HeldCard? _shown;
  _DragPhase? _phase;

  @override
  void initState() {
    super.initState();
    widget.drag.addListener(_onDrag);
  }

  @override
  void dispose() {
    widget.drag.removeListener(_onDrag);
    _lift.dispose();
    _return.dispose();
    super.dispose();
  }

  void _onDrag() {
    final TableDrag(:_held, :_phase) = widget.drag;
    final isNew = !identical(_held, _shown);
    final turnsBack = _held != null && _phase != this._phase;
    setState(() {
      _shown = _held;
      this._phase = _phase;
    });
    if (_held == null) return;
    final isStill = MediaQuery.disableAnimationsOf(context);
    if (isNew) {
      _return.value = 0;
      if (isStill) {
        _lift.value = 1;
      } else {
        _lift.forward(from: 0);
      }
    }
    if (turnsBack && _phase == .goingBack) {
      if (isStill) {
        widget.drag._clear();
      } else {
        _return.forward(from: 0);
      }
    }
  }

  Rect _placeOf(HeldCard held) {
    final home = widget.drag._rectOf(held.id);
    final inHand = home?.width ?? held.widthInPlay;
    final up = Curves.easeOutCubic.transform(_lift.value);
    final width = inHand + (held.widthInPlay - inHand) * up;
    final height = width * BoardCardTile.ratio;
    final pointer = widget.drag._pointer.value;
    final place = Rect.fromLTWH(
      pointer.dx - held.grip.dx * width,
      // Above the finger, so that the card can be seen.
      pointer.dy -
          held.grip.dy * height -
          (held.isTouch ? height * HeldCard._aboveFinger : 0) * up,
      width,
      height,
    );
    return Rect.lerp(
      place,
      home ?? place,
      Curves.easeInOutCubic.transform(_return.value),
    )!;
  }

  @override
  Widget build(BuildContext context) {
    final held = _shown;
    if (held == null) return const SizedBox.shrink();
    final drag = widget.drag;
    if (held.isAttack) {
      return AttackArrow(
        key: const ValueKey('corsair_attack_aim'),
        from: () => drag._rectOf(held.id),
        to: drag._goal,
        progress: ReverseAnimation(_return),
        moves: Listenable.merge([drag._pointer, drag._table?._scrolled]),
        isMine: true, // Only cards at the bottom can be picked up.
        isSure: drag.aimedAt != null,
      );
    }
    return AnimatedBuilder(
      animation: Listenable.merge([drag._pointer, _lift, _return]),
      child: RepaintBoundary(
        child: FittedBox(
          child: DecoratedBox(
            key: const ValueKey('corsair_carried_card'),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(10)),
              boxShadow: [
                BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 22,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: held.picture,
          ),
        ),
      ),
      builder: (_, child) => Stack(
        children: [
          Positioned.fromRect(
            rect: drag._place = _placeOf(held),
            child: child!,
          ),
        ],
      ),
    );
  }
}

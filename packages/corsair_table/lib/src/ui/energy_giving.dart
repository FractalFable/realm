part of 'game_table_screen.dart';

/// Dragging active Energy onto an own Leader or Character. How high up on the
/// card it is let go says how much of it the card gets.
final class const EnergyTokenDrag();

/// What the own [card] would be with each amount of Energy that it can get.
List<EnergyStep> _energySteps(
  TableActive active,
  CardCatalog catalog,
  CardInstance card,
) => energySteps(
  active.projectedState,
  catalog,
  seat: active.bottomSeat,
  card: card,
  targets:
      _resolveHints(active, catalog).attackTargetsByAttacker[card.instanceId] ??
      const {},
);

/// A card on the board on which Energy can be dropped if it is an own one. It
/// fills up to the pointer, or only shows its new power if the player already
/// holds a certain amount with a mouse.
class const _CardDropTarget({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableLegalHints hints,
  required final CardInstance card,
  required final bool isOwn,

  /// How much Energy the player holds over this card.
  required final int held,

  /// Whether a finger holds it. What it holds is drawn above it, where it would
  /// cover the new power on the card.
  required final bool isHeldByTouch,

  /// The wheel of the mouse was turned over this card.
  required final ValueChanged<PointerScrollEvent>? onWheel,

  /// Energy was let go over this card.
  required final ValueChanged<int> onGive,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_CardDropTarget> createState() => _CardDropTargetState();
}

class _CardDropTargetState extends State<_CardDropTarget> {
  /// How much Energy the card gets if it is let go now.
  int? _amount;

  bool get _canGet =>
      widget.isOwn &&
      widget.hints.energyTargetIds.contains(widget.card.instanceId);

  void _move(DragTargetDetails<EnergyTokenDrag> details) {
    if (!_canGet) return;
    final box = context.findRenderObject()! as RenderBox;
    final most = widget.active.bottomBoard.activeEnergy;
    final fromBelow =
        1 - box.globalToLocal(details.offset).dy / box.size.height;
    final amount = (fromBelow * most)
        .ceil()
        .clamp(1, math.max(1, most))
        .toInt();
    if (amount != _amount) setState(() => _amount = amount);
  }

  void _drop(DragTargetDetails<EnergyTokenDrag> details) {
    final amount = math.min(
      _amount ?? 1,
      math.max(1, widget.active.bottomBoard.activeEnergy),
    );
    setState(() => _amount = null);
    widget.onGive(amount);
  }

  @override
  Widget build(BuildContext context) =>
      WheelListener(onWheel: widget.onWheel, child: _target());

  Widget _target() => DragTarget<EnergyTokenDrag>(
    onWillAcceptWithDetails: (_) => _canGet,
    onMove: _move,
    onLeave: (_) => setState(() => _amount = null),
    onAcceptWithDetails: _drop,
    builder: (context, candidate, _) {
      if (candidate.isEmpty && widget.held == 0) return widget.child;
      final most = widget.active.bottomBoard.activeEnergy;
      return Stack(
        clipBehavior: .none,
        children: [
          DecoratedBox(
            position: .foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.colors.brand, width: 3),
            ),
            child: widget.child,
          ),
          // How much it is was chosen at the pool already.
          if (_amount == null &&
              widget.held > 0 &&
              !widget.isHeldByTouch &&
              most > 0)
            Positioned.fill(
              child: EnergyResult(
                step: _energySteps(
                  widget.active,
                  widget.catalog,
                  widget.card,
                )[math.min(widget.held, most) - 1],
              ),
            )
          else if (_amount ?? (widget.held > 0 ? widget.held : null)
              case final amount? when most > 0)
            Positioned.fill(
              child: EnergyFill(
                steps: _energySteps(widget.active, widget.catalog, widget.card),
                // It may have become less since the pointer moved.
                amount: math.min(amount, most),
                words: widget.catalog.words,
              ),
            ),
        ],
      );
    },
  );
}

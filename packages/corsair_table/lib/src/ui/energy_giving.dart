part of 'game_table_screen.dart';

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

/// A card on the board on which something can be dropped: an attacker on one of
/// the opponent, and Energy on an own one, which fills up to the pointer.
class const _CardDropTarget({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableLegalHints hints,
  required final CardInstance card,
  required final bool isOwn,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_CardDropTarget> createState() => _CardDropTargetState();
}

class _CardDropTargetState extends State<_CardDropTarget> {
  /// How much Energy the card gets if it is let go now.
  int? _amount;

  bool _accepts(TableDragPayload data) {
    final id = widget.card.instanceId;
    return switch (data) {
      EnergyTokenDrag() =>
        widget.isOwn && widget.hints.energyTargetIds.contains(id),
      AttackerCardDrag(:final instanceId) =>
        !widget.isOwn &&
            (widget.hints.attackTargetsByAttacker[instanceId]?.contains(id) ??
                false),
      HandCardDrag() => false,
    };
  }

  void _move(DragTargetDetails<TableDragPayload> details) {
    if (details.data is! EnergyTokenDrag || !_accepts(details.data)) return;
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

  void _drop(DragTargetDetails<TableDragPayload> details) {
    final id = widget.card.instanceId;
    final action = switch (details.data) {
      EnergyTokenDrag() => AttachEnergyAction(
        targetInstanceId: id,
        amount: math.min(
          _amount ?? 1,
          math.max(1, widget.active.bottomBoard.activeEnergy),
        ),
      ),
      AttackerCardDrag(:final instanceId) => DeclareAttackAction(
        attackerInstanceId: instanceId,
        targetInstanceId: id,
      ),
      HandCardDrag() => null,
    };
    setState(() => _amount = null);
    if (action != null) {
      unawaited(context.read<TableCubit>().submitAction(action));
    }
  }

  @override
  Widget build(BuildContext context) => DragTarget<TableDragPayload>(
    onWillAcceptWithDetails: (details) => _accepts(details.data),
    onMove: _move,
    onLeave: (_) => setState(() => _amount = null),
    onAcceptWithDetails: _drop,
    builder: (context, candidate, _) {
      if (candidate.isEmpty) return widget.child;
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
          if (_amount case final amount? when most > 0)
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

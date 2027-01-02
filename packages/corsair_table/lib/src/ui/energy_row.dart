import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'playmat_plan.dart';
import 'table_effects.dart';

/// The Energy of a player as cards on their mat: the active ones upright, and
/// then the rested ones on their side. What cards have got is only counted.
class const EnergyRow({
  required final ProjectedPlayerBoard board,

  /// What the operator calls Energy.
  required final String label,

  /// How much is active, if it is less than the match says, because the player
  /// holds some of it.
  final int? active,
  super.key,
}) extends StatelessWidget {
  static const _gap = 5.0;

  @override
  Widget build(BuildContext context) {
    final seen = energySeen(context, board);
    final given = [
      board.leader,
      ...board.characters,
    ].fold(0, (sum, card) => sum + cardSeen(context, card).attachedEnergy);
    final active = this.active ?? seen.active;
    final rested = math.max(0, seen.total - seen.active - given);
    final colors = context.colors;
    final numbers = 'Active $active · Rested $rested · Given $given';
    return Semantics(
      container: true,
      label: '$label: $numbers',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.ground.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.line),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 3, 6, 0),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Stack(
                    children: _cards(
                      context,
                      box.biggest,
                      active: active,
                      rested: rested,
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: MediaQuery.textScalerOf(context)
                    .scale(PlaymatPlan.labelHeight),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: .scaleDown,
                        alignment: .centerLeft,
                        child: Text(
                          numbers,
                          key: ValueKey('corsair_energy_${board.seat.name}'),
                          style: context.texts.small.copyWith(
                            color: colors.ink,
                            fontWeight: .w700,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                    Text(
                      label,
                      style: context.texts.small.copyWith(
                        color: colors.inkSoft,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// All cards in the middle of [room], on top of each other where there are
  /// too many to lie side by side.
  List<Widget> _cards(
    BuildContext context,
    Size room, {
    required int active,
    required int rested,
  }) {
    final look = LookScope.of(context).energyGiving;
    final count = active + rested;
    if (count == 0 || room.height < 8) return const [];
    final height = room.height;
    final width = height / EnergyCard.heightFor(1);
    double widthOf(int i) => i < active ? width : height;
    final last = widthOf(count - 1);
    // How far each of the others moves the next one.
    final steps = [for (var i = 0; i < count - 1; i++) widthOf(i) + _gap];
    final wanted = steps.fold<double>(0, (sum, step) => sum + step);
    final share = wanted == 0
        ? 1.0
        : ((room.width - last) / wanted).clamp(0.0, 1.0);
    var left = (room.width - last - wanted * share) / 2;
    return [
      for (var i = 0; i < count; i++)
        Positioned(
          key: ValueKey('energy_$i'),
          left: () {
            final at = left;
            if (i < count - 1) left += steps[i] * share;
            return at;
          }(),
          top: i < active ? 0 : (height - width) / 2,
          child: i < active
              ? EnergyCard(look: look, width: width)
              : Opacity(
                  opacity: 0.6,
                  child: RotatedBox(
                    quarterTurns: 1,
                    child: EnergyCard(look: look, width: width),
                  ),
                ),
        ),
    ];
  }
}

/// What is left in the deck of Energy, with its number.
class const EnergyDeckPile({
  required final int count,

  /// What the operator calls Energy.
  required final String label,
  super.key,
}) extends StatelessWidget {
  static const _below = 4.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final look = LookScope.of(context).energyGiving;
    return Semantics(
      container: true,
      label: '$label deck: $count',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = math.min(
            box.maxWidth - _below,
            (box.maxHeight - _below) / EnergyCard.heightFor(1),
          );
          final height = EnergyCard.heightFor(width);
          return Center(
            child: SizedBox(
              width: width + _below,
              height: height + _below,
              child: Stack(
                children: [
                  if (count == 0)
                    Container(
                      width: width,
                      height: height,
                      decoration: BoxDecoration(
                        color: colors.sunken,
                        borderRadius: EnergyCard.cornersFor(width),
                        border: Border.all(color: colors.line),
                      ),
                    ),
                  for (var i = math.min(count - 1, 2); i >= 0; i--)
                    Positioned(
                      left: i * 2,
                      top: i * 2,
                      child: EnergyCard(look: look, width: width),
                    ),
                  Positioned(
                    left: 4,
                    right: 4 + _below,
                    bottom: 4 + _below,
                    child: FittedBox(
                      fit: .scaleDown,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          'Deck $count',
                          style: context.texts.tiny.copyWith(
                            color: colors.ink,
                            fontWeight: .w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

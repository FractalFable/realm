import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_state.dart';
import '../../look/player_look.dart';
import '../../look/player_looks.dart';
import '../card_tile.dart';
import '../coach.dart';
import '../edge_shapes.dart';
import '../energy_pool_art.dart';
import '../reactions.dart';
import '../table_effects.dart';
import '../table_zones.dart';

/// The name of a player, their hand if it is hidden, and their Energy. What
/// they say appears here, so that it covers no card.
class const PlayerStrip({
  required final TableActive active,
  required final ProjectedPlayerBoard board,
  required final String handle,
  required final CardCatalog catalog,

  /// In one line, as in the bar of a phone.
  required final bool inLine,

  /// Whether it is to be seen from further away.
  final bool isLarge = false,

  /// Beside the name.
  final Widget? trailing,

  /// Beside the Energy, unless all is in one line.
  final Widget? besideEnergy,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hasTurn = active.projectedState.activePlayer == board.seat;
    // Large text needs the line for what there is to do.
    final hasHandLine =
        isLarge && MediaQuery.textScalerOf(context).scale(10) <= 13;
    final name = NameWithCoach(
      active: active,
      seat: board.seat,
      name: Text(
        handle,
        maxLines: 1,
        overflow: .ellipsis,
        style: context.texts.name.copyWith(
          color: hasTurn ? context.colors.brand : null,
        ),
      ),
    );
    final hand = board.visibleHand != null && active.mode != .replay
        ? null
        : EffectAnchor(
            place: .hand(board.seat),
            child: HandCount(
              count: board.handCount,
              isMine: board.seat == active.bottomSeat,
              isLarge: hasHandLine,
            ),
          );
    final energy = EffectAnchor(
      place: .energy(board.seat),
      child: EnergyCount(
        board: board,
        label: catalog.words.energy,
        isLarge: isLarge,
      ),
    );
    return ReactionBubbleArea(
      seat: board.seat,
      handle: handle,
      reaction: active.emotes[board.seat],
      child: inLine
          ? FittedBox(
              fit: .scaleDown,
              child: Row(spacing: 10, children: [name, ?hand, energy]),
            )
          : Column(
              crossAxisAlignment: .stretch,
              spacing: 4,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(child: name),
                    if (!hasHandLine) ?hand,
                    ?trailing,
                  ],
                ),
                if (hasHandLine) ?hand,
                if (besideEnergy case final beside?)
                  // Below each other where large text needs the room.
                  Wrap(
                    alignment: .spaceBetween,
                    crossAxisAlignment: .center,
                    spacing: 8,
                    children: [energy, beside],
                  )
                else
                  Align(alignment: .centerLeft, child: energy),
              ],
            ),
    );
  }
}

/// How many cards are in a hand that the viewer cannot see. What somebody can
/// still do depends on it, so it has to be found at a glance.
class const HandCount({
  required final int count,

  /// Whether it is the hand of the side at the bottom of the table.
  required final bool isMine,

  /// Whether there is a line for it, with the back of each card.
  required final bool isLarge,
  super.key,
}) extends StatelessWidget {
  static const _back = Size(28, 39);

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final colors = context.colors;
    final label = Text(
      'Hand',
      style: texts.small.copyWith(color: colors.ink, fontWeight: .w600),
    );
    final number = Text(
      '$count',
      style: (isLarge ? texts.title : texts.name).copyWith(
        fontFamily: texts.name.fontFamily,
        color: colors.ink,
        fontWeight: .w800,
        height: 1.1,
      ),
    );
    final backs = SizedBox(
      height: _back.height,
      child: LayoutBuilder(
        builder: (_, box) {
          // Closer to each other the more there are.
          final step = count < 2
              ? 0.0
              : math.min(
                  _back.width * 0.7,
                  (box.maxWidth - _back.width) / (count - 1),
                );
          return Stack(
            children: [
              for (var i = 0; i < count; i++)
                Positioned(
                  left: i * step,
                  child: CardBackTile(
                    isMine: isMine,
                    width: _back.width,
                    height: _back.height,
                  ),
                ),
            ],
          );
        },
      ),
    );
    return Semantics(
      container: true,
      label: 'Hand: $count',
      excludeSemantics: true,
      child: isLarge
          ? Row(
              spacing: 8,
              children: [
                label,
                number,
                Expanded(child: backs),
              ],
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                color: colors.leafSoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.lineStrong),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                child: Row(
                  mainAxisSize: .min,
                  spacing: 5,
                  children: [label, number],
                ),
              ),
            ),
    );
  }
}

/// The color of a side: that of its mat, or else one of the app.
Color accentOfSeat(BuildContext context, {required bool isMine}) {
  final look = LookScope.of(context);
  return switch (look.side(isMine: isMine).mat) {
    DrawnDesign(:final color) when !look.isOneMat => color.accent,
    _ => isMine ? context.colors.brand : InkColors.coral,
  };
}

/// The name of a player on a piece of paper that comes in from the edge of the
/// page. Whoever has the turn has the bright one.
class const NamePlate({
  required final TableActive active,
  required final PlayerSeat seat,
  required final String handle,

  /// How wide the column is that it is in.
  required final double width,

  /// Whether that column is on the right.
  final bool isRight = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hasTurn = active.projectedState.activePlayer == seat;
    final side = accentOfSeat(context, isMine: seat == active.bottomSeat);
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
bool hasEnergyPicture(BuildContext context, CardCatalog catalog) =>
    LookScope.of(context).energyGiving.hasPool && catalog.rules.uses(.attach);

/// The pool of the player of [board], with what is still active in it.
class const EnergyPicture({
  required final ProjectedPlayerBoard board,
  required final double width,

  /// Whether it can be as high as it wants.
  required final bool hasRoom,
  super.key,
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

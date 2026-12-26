import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_art.dart';
import 'card_tile.dart';

/// How large the cards on the table are, and how a board is laid out.
///
/// It depends only on the size of the screen, so that cards do not change
/// their size when a prompt appears or a button is added.
@immutable
class const TableMetrics._({
  /// Whether the Characters have a row of their own.
  required final bool stacked,

  /// How wide a card in play is.
  required final double cardWidth,

  /// How wide the place of a card in play is.
  required final double slotWidth,

  /// How wide a card in the hand is.
  required final double handCardWidth,

  /// The room between two places.
  required final double gap,
}) {
  /// Finds the largest cards with which both boards fit on [screen].
  factory TableMetrics.fit(Size screen, {required double textScale}) {
    final compact = screen.width < 600;
    final grow = textScale.clamp(1.0, 1.6);
    final hand = grow * (compact || screen.height < 500 ? 84 : 114);
    final gap = compact ? 4.0 : 8.0;
    // Around the zones: the top bar, the hand, the hint, and the headers.
    final around = compact ? 330 : 294;
    final height =
        screen.height - around * grow - BoardCardTile.heightFor(hand);
    final width = math.min(screen.width, maxWidth) - (compact ? 28 : 56);
    TableMetrics layout({required bool stacked}) {
      final rows = stacked ? 4 : 2;
      final byHeight = (height - (stacked ? 2 * gap : 0)) / rows / 1.24;
      final byWidth = stacked
          ? (width - 4 * gap) / 5
          : (width - 2 * sideWidth * grow - 8 * gap) / 7;
      final least = 60 * grow;
      final card = math.min(math.max(byHeight, least), byWidth);
      final cardWidth = card.clamp(54 * grow, 190 * grow).floorToDouble();
      return TableMetrics._(
        stacked: stacked,
        cardWidth: cardWidth,
        slotWidth: byWidth
            .clamp(cardWidth, BoardCardTile.heightFor(cardWidth))
            .floorToDouble(),
        handCardWidth: hand,
        gap: gap,
      );
    }

    final two = layout(stacked: true);
    final one = layout(stacked: false);
    return compact || (height > 480 && two.cardWidth > one.cardWidth)
        ? two
        : one;
  }

  /// How wide the table gets on a large screen.
  static const maxWidth = 1600.0;

  /// How wide Life and the piles are beside a single row of cards.
  static const sideWidth = 68.0;

  double get cardHeight => BoardCardTile.heightFor(cardWidth);
}

/// A place without a card: a shallow dent in the mat.
class const EmptySlot({
  required final String label,
  required final IconData icon,
  required final TableMetrics metrics,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: 'Empty $label slot',
      child: SizedBox(
        width: metrics.slotWidth,
        height: metrics.cardHeight,
        child: Center(
          child: Container(
            width: metrics.cardWidth,
            height: metrics.cardHeight,
            decoration: BoxDecoration(
              color: colors.line.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: colors.line),
          ),
        ),
      ),
    );
  }
}

/// The Energy of a player as tokens that can be counted.
class const EnergyTokens({
  required final ProjectedPlayerBoard board,

  /// What the operator calls Energy.
  required final String label,
  required final bool compact,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ProjectedPlayerBoard(:activeEnergy, :restedEnergy, :energyDeck) =
        board;
    final cards = [board.leader, ...board.characters];
    final attached = cards.fold(0, (sum, card) => sum + card.attachedEnergy);
    final message =
        '$label: $activeEnergy active, $restedEnergy rested, '
        '$attached attached to cards, $energyDeck left in its deck';
    return RealmTooltip(
      message: message,
      child: ExcludeSemantics(
        child: Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: .center,
          children: [
            Text(
              '$label $activeEnergy/${activeEnergy + restedEnergy}',
              style: context.texts.small.copyWith(
                color: colors.ink,
                fontWeight: .w600,
              ),
            ),
            Wrap(
              spacing: 3,
              runSpacing: 3,
              children: [
                for (var i = 0; i < activeEnergy + restedEnergy; i++)
                  _Token(
                    key: ValueKey('corsair_energy_${board.seat.name}_$i'),
                    active: i < activeEnergy,
                  ),
              ],
            ),
            Text(
              compact ? '+$energyDeck' : '+$energyDeck left',
              style: context.texts.tiny,
            ),
          ],
        ),
      ),
    );
  }
}

/// One token: full and with a bolt while active, an empty ring once rested.
class const _Token({required final bool active, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 17,
      height: 17,
      decoration: BoxDecoration(
        shape: .circle,
        color: active ? colors.leaf : null,
        border: Border.all(color: active ? colors.leaf : colors.lineStrong),
      ),
      child: active
          ? Icon(RealmIcons.lightning, size: 11, color: colors.ground)
          : null,
    );
  }
}

/// A small pile of cards with its name and count, such as the deck.
class const CardPile({
  required final String label,
  required final int count,
  required final double width,
  required final double height,

  /// The card that lies open on top. A card back if null.
  final CardDefinition? top,

  /// Opens the pile, where that is allowed.
  final VoidCallback? onPressed,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corners = BorderRadius.circular(8);
    final face = Container(
      clipBehavior: .antiAlias,
      foregroundDecoration: BoxDecoration(
        borderRadius: corners,
        border: Border.all(color: count == 0 ? colors.line : colors.lineStrong),
      ),
      decoration: BoxDecoration(
        color: count == 0 ? colors.sunken : colors.leafSoft,
        borderRadius: corners,
      ),
      child: switch (top) {
        _ when count == 0 => null,
        final card? => CardArt(card: card),
        null => Icon(RealmIcons.sailboat, size: 20, color: colors.leaf),
      },
    );
    final pile = SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: .expand,
        children: [
          // The cards below the top one.
          for (var i = math.min(count - 1, 2); i > 0; i--)
            Padding(
              padding: EdgeInsets.only(left: i * 2, top: i * 2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.raised,
                  borderRadius: corners,
                  border: Border.all(color: colors.lineStrong),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 4, bottom: 4),
            child: face,
          ),
          Align(
            alignment: .bottomCenter,
            child: Container(
              margin: const EdgeInsets.fromLTRB(2, 2, 6, 7),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(5),
              ),
              child: FittedBox(
                fit: .scaleDown,
                child: Text(
                  '$label $count',
                  maxLines: 1,
                  style: context.texts.tiny.copyWith(
                    color: onPressed == null ? colors.ink : colors.brand,
                    fontWeight: .w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return onPressed == null
        ? pile
        : RealmPressable(onPressed: onPressed, corners: corners, child: pile);
  }
}

/// Says whose turn it is, so that nobody has to look for it.
class const TurnMarker({
  required final String handle,

  /// Whether that is the person who looks at the table.
  required final bool mine,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = mine ? colors.onBrand : colors.ink;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: mine ? colors.brand : colors.sunken,
          borderRadius: Leaf.small,
        ),
        child: Row(
          mainAxisSize: .min,
          spacing: 6,
          children: [
            Icon(
              mine ? RealmIcons.play : RealmIcons.hourglass,
              color: color,
              size: 16,
            ),
            Flexible(
              child: Text(
                mine ? 'Your turn' : "$handle's turn",
                maxLines: 1,
                overflow: .ellipsis,
                style: context.texts.small.copyWith(
                  color: color,
                  fontWeight: .w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

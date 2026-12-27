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

  /// How wide a card in the hand is.
  required final double handCardWidth,

  /// How wide Life and the piles are.
  required final double sideWidth,

  /// The room between two places.
  required final double gap,
}) {
  /// Finds the largest cards with which both boards and the hand fit on
  /// [screen].
  factory TableMetrics.fit(
    Size screen, {
    required double textScale,

    /// How many places for Characters a board shows.
    int places = 5,
  }) {
    // Beside the Characters, or in a row of their own: Life, the Leader, the
    // Stage, and the two piles.
    final across = math.max(places, 5);
    final compact = screen.width < 600;
    final grow = textScale.clamp(1.0, 1.6);
    final gap = compact ? 4.0 : 8.0;
    final width = screen.width - (compact ? 12 : 24);
    TableMetrics layout({required bool stacked}) {
      final rows = stacked ? 4 : 2;
      // The top bar, the hint, and on a phone the buttons below the hand.
      final around = compact
          ? 196 * grow
          : (isShort(screen.height) ? 110 : 126) * grow;
      final height = screen.height - around - (rows + 2) * gap;
      final least = (compact ? 48 : 56) * grow;
      final byWidth = stacked
          ? (width - (across - 1) * gap) / across
          : (width - 2 * least - (places + 3) * gap) / (places + 2);
      // The hand gets a little less than a row of the table, but on a phone
      // that would be too little to read.
      final byHeight =
          height / (rows + (compact ? 1 : 0.76)) / BoardCardTile.ratio;
      final card = math.max(math.min(byHeight, byWidth), least);
      final cardWidth = math.min(card, byWidth).floorToDouble();
      final rest = height - rows * BoardCardTile.heightFor(cardWidth);
      return TableMetrics._(
        stacked: stacked,
        cardWidth: cardWidth,
        handCardWidth: (rest / BoardCardTile.ratio)
            .clamp(least, math.max(least, cardWidth * (stacked ? 1.6 : 1)))
            .floorToDouble(),
        sideWidth: stacked
            ? cardWidth
            : ((width - (places + 2) * cardWidth - (places + 3) * gap) / 2)
                  .clamp(least, math.max(least, cardWidth * 0.8))
                  .floorToDouble(),
        gap: gap,
      );
    }

    final two = layout(stacked: true);
    final one = layout(stacked: false);
    return compact || two.cardWidth > one.cardWidth ? two : one;
  }

  /// Whether a screen is so low that the bars have to be thin, as on a phone
  /// that lies on its side.
  static bool isShort(double height) => height < 500;

  /// The most places for Characters on a board that are drawn while empty.
  static const maxPlaces = 8;

  /// How many places for Characters a board with [inPlay] of them shows, if
  /// the rules allow [allowed].
  static int placesFor({required int allowed, int inPlay = 0}) =>
      math.min(allowed, math.max(inPlay + 1, maxPlaces));

  double get cardHeight => BoardCardTile.heightFor(cardWidth);

  double get handCardHeight => BoardCardTile.heightFor(handCardWidth);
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
        width: metrics.cardWidth,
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

  /// Whether the tokens are to be seen from further away.
  final bool large = false,

  /// Whether the tokens come below the words, in a narrow column.
  final bool stacked = false,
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
    final left = Text(
      compact ? '+$energyDeck' : '+$energyDeck left',
      style: context.texts.tiny,
    );
    return Semantics(
      container: true,
      child: RealmTooltip(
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
              if (stacked) left,
              Wrap(
                spacing: 3,
                runSpacing: 3,
                children: [
                  for (var i = 0; i < activeEnergy + restedEnergy; i++)
                    EnergyToken(
                      key: ValueKey('corsair_energy_${board.seat.name}_$i'),
                      active: i < activeEnergy,
                      size: large ? 24 : 17,
                    ),
                ],
              ),
              if (!stacked) left,
            ],
          ),
        ),
      ),
    );
  }
}

/// One token: full and with a bolt while active, an empty ring once rested.
class const EnergyToken({
  required final bool active,
  required final double size,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: .circle,
        color: active ? colors.leaf : null,
        border: Border.all(color: active ? colors.leaf : colors.lineStrong),
      ),
      child: active
          ? Icon(RealmIcons.lightning, size: size * 0.65, color: colors.ground)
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

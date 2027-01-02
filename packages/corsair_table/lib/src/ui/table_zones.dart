import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';
import 'playmat_plan.dart';
import 'table_effects.dart' show energySeen;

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

  /// Where everything is on a page with two playmats. `null` on any other.
  final PlaymatPlan? plan,
}) {
  /// The cards on the two mats of [plan].
  factory onMats(PlaymatPlan plan) => TableMetrics._(
    stacked: true,
    cardWidth: plan.cardWidth,
    handCardWidth: plan.handCardWidth,
    sideWidth: plan.life.width,
    gap: plan.down,
    plan: plan,
  );

  /// Finds the largest cards with which both boards and the hand fit into
  /// [room], which is the page without its bars.
  factory TableMetrics.fit(
    Size room, {
    required double textScale,

    /// Whether the bars are above and below the table and not beside it.
    required bool isPhone,

    /// How many places for Characters a board shows.
    int places = 5,

    /// For how many hands there has to be room.
    int hands = 1,

    /// How narrow a card may get before the table scrolls instead.
    double? minCardWidth,
  }) {
    // Beside the Characters, or in a row of their own: Life, the Leader, the
    // Stage, and the two piles.
    final across = math.max(places, 5);
    final grow = textScale.clamp(1.0, 1.6);
    final gap = room.width < 700 ? 4.0 : 8.0;
    final width = room.width - (isPhone ? 12 : 24);
    TableMetrics layout({required bool stacked}) {
      final rows = stacked ? 4 : 2;
      // The lines around the boards, and the edges of the hand.
      final height = room.height - 22 - (rows + 1 + hands) * gap;
      final least = (minCardWidth ?? (isPhone ? 48 : 56)) * grow;
      // Life and the piles are narrower than a card, but not too narrow.
      // The line before the Characters lies between two gaps.
      final line = places > 0 ? gap + ZoneDivider.width : 0;
      final gaps = (places + 3) * gap + line;
      final beside = (width - gaps) / (places + 2 + 2 * _sideShare);
      final byWidth = stacked
          ? (width - (across - 1) * gap) / across
          : beside * _sideShare >= least
          ? beside
          : (width - 2 * least - gaps) / (places + 2);
      // The hand gets a little less than a row of the table, but on a phone
      // that would be too little to read.
      final share = isPhone && hands < 2 ? 1 : 0.76;
      final byHeight = height / (rows + hands * share) / BoardCardTile.ratio;
      final card = math.max(math.min(byHeight, byWidth), least);
      final cardWidth = math.min(card, byWidth).floorToDouble();
      final rest = height - rows * BoardCardTile.heightFor(cardWidth);
      return TableMetrics._(
        stacked: stacked,
        cardWidth: cardWidth,
        handCardWidth: (rest / math.max(hands, 1) / BoardCardTile.ratio)
            .clamp(
              least,
              math.max(
                math.max(least, 110),
                cardWidth * (stacked ? 1.6 : 1.25),
              ),
            )
            .floorToDouble(),
        sideWidth: stacked
            ? cardWidth
            : ((width - (places + 2) * cardWidth - gaps) / 2)
                  .clamp(least, math.max(least, cardWidth * 0.8))
                  .floorToDouble(),
        gap: gap,
      );
    }

    final two = layout(stacked: true);
    final one = layout(stacked: false);
    return isPhone || two.cardWidth > one.cardWidth ? two : one;
  }

  /// How wide Life and the piles are at least, beside a card: enough for two
  /// whole cards on top of each other to be as high as one in play.
  static const _sideShare = 0.49;

  /// The most places for Characters on a board that are drawn while empty.
  static const maxPlaces = 8;

  /// How many places for Characters a board with [inPlay] of them shows, if
  /// the rules allow [allowed].
  static int placesFor({required int allowed, int inPlay = 0}) =>
      math.min(allowed, math.max(inPlay + 1, maxPlaces));

  /// How many places for Characters [board] shows, with those between the ones
  /// that are taken.
  static int placesOn(BoardView board, {required int allowed}) => placesFor(
    allowed: allowed,
    inPlay: board.characterSpots.fold(0, (most, i) => math.max(most, i + 1)),
  );

  /// Whether a [page] is so wide that what is no card goes beside the table.
  static bool hasRail(Size page) =>
      page.width >= 640 && page.width > page.height * 1.15;

  /// Whether that column is high enough to show a card, or the log.
  static bool hasRoomyRail(Size page) => hasRail(page) && page.height >= 600;

  double get cardHeight => BoardCardTile.heightFor(cardWidth);

  /// How high a board is, with its edges.
  double get boardHeight =>
      plan?.board.height ?? (stacked ? 2 : 1) * (cardHeight + gap) + gap + 2;

  double get handCardHeight => BoardCardTile.heightFor(handCardWidth);
}

/// A place without a card: a shallow dent in the mat.
class const EmptySlot({
  required final String label,
  required final IconData icon,
  required final TableMetrics metrics,

  /// Whether it is on a playmat with a design, and not on a plain one.
  final bool isOnDesign = false,

  /// Puts the chosen card of the hand here, while there is one for it.
  final VoidCallback? onPlace,

  /// How a test finds it while a card can be put here.
  final String? identifier,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isShown = LookScope.of(context).showsPlaces;
    return Semantics(
      label: onPlace == null ? 'Empty $label slot' : 'Play to $label',
      identifier: onPlace == null ? null : identifier,
      button: onPlace != null,
      onTap: onPlace,
      child: GestureDetector(
        behavior: .opaque,
        excludeFromSemantics: true,
        onTap: onPlace,
        child: SizedBox(
          width: metrics.cardWidth,
          height: metrics.cardHeight,
          child: isShown
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: isOnDesign
                        ? colors.ground.withValues(alpha: 0.4)
                        : colors.line.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: isOnDesign ? colors.inkSoft : colors.line,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

/// A softly glowing line between the Leader and the Stage, and the Characters
/// beside them.
class const ZoneDivider({
  required final double height,

  /// Whether it is on a playmat with a design, and not on a plain one.
  final bool isOnDesign = false,
  super.key,
}) extends StatelessWidget {
  static const width = 2.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomPaint(
      size: Size(width, height),
      painter: ZoneDividerPainter(isOnDesign ? colors.ink : colors.inkSoft),
    );
  }
}

/// Paints a [ZoneDivider]. Its glow takes no room of its own.
class const ZoneDividerPainter(final Color color) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Offset.zero & size;
    // Both fade out at the ends.
    Paint fading(double alpha) {
      final full = color.withValues(alpha: alpha);
      final clear = color.withValues(alpha: 0);
      return Paint()
        ..shader = LinearGradient(
          begin: .topCenter,
          end: .bottomCenter,
          colors: [clear, full, full, clear],
          stops: const [0, 0.2, 0.8, 1],
        ).createShader(line);
    }

    canvas
      ..drawRect(
        Rect.fromLTRB(-2, 0, size.width + 2, size.height),
        fading(0.6)..maskFilter = const MaskFilter.blur(.normal, 4),
      )
      ..drawRect(line, fading(0.85));
  }

  @override
  bool shouldRepaint(ZoneDividerPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// The Energy of a player: how much is active, of all that is in play.
class const EnergyCount({
  required final ProjectedPlayerBoard board,

  /// What the operator calls Energy.
  required final String label,

  /// Whether it is to be seen from further away.
  final bool isLarge = false,

  /// Instead of the [label], which the tooltip still says.
  final Widget? picture,

  /// How the picture and the number line up where the place is so narrow that
  /// the number is below the picture.
  final WrapAlignment alignment = .start,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final ink = context.colors.ink;
    final ProjectedPlayerBoard(:activeEnergy, :restedEnergy, :energyDeck) =
        board;
    final cards = [board.leader, ...board.characters];
    final attached = cards.fold(0, (sum, card) => sum + card.attachedEnergy);
    final seen = energySeen(context, board);
    final amount = Text(
      '${seen.active}/${seen.total}',
      key: ValueKey('corsair_energy_${board.seat.name}'),
      style: (isLarge ? texts.title : texts.name).copyWith(
        fontFamily: texts.name.fontFamily,
        color: ink,
        fontWeight: .w800,
        height: 1.1,
      ),
    );
    return Semantics(
      container: true,
      child: RealmTooltip(
        message:
            '$label: $activeEnergy active, $restedEnergy rested, '
            '$attached attached to cards, $energyDeck left in its deck',
        child: ExcludeSemantics(
          child: Wrap(
            spacing: isLarge ? 8 : 5,
            alignment: alignment,
            crossAxisAlignment: .center,
            children: [
              picture ??
                  Text(
                    label,
                    style: texts.small.copyWith(color: ink, fontWeight: .w600),
                  ),
              if (picture == null) amount else InkPlate.tag(child: amount),
            ],
          ),
        ),
      ),
    );
  }
}

/// One token: with the sign that the player chose for it while active, an empty
/// ring once rested.
class const EnergyToken({
  required final bool active,
  required final double size,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = LookScope.of(context).signOf(.energy);
    if (active && style != .bolt) return SignArt(style: style, size: size);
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

/// One side of a small card: a card back, or [card] with the same numbers as in
/// play.
class const CardFace({
  /// Whether it belongs to the side at the bottom of the table. Each side has
  /// its own sleeves.
  required final bool isMine,

  /// What the game calls its parts.
  required final GameWords words,

  /// The card that lies face up. A card back if null.
  final CardDefinition? card,

  /// Whether a bright edge tells it from the cards around it.
  final bool isMarked = false,
  super.key,
}) extends StatelessWidget {
  /// As wide as a card in play. A smaller one is that card from further away, so
  /// that its words fit.
  static const _wholeWidth = 114.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corners = BorderRadius.circular(8);
    if (card case final card?) {
      // A custom frame is the edge, and shines beyond it.
      return Container(
        foregroundDecoration: isMarked
            ? BoxDecoration(
                borderRadius: corners,
                border: Border.all(color: colors.brand, width: 2),
              )
            : card.changes == null
            ? BoxDecoration(
                borderRadius: corners,
                border: Border.all(color: colors.lineStrong),
              )
            : null,
        // The pile or the Life says what it is.
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (_, box) => FittedBox(
              fit: .fill,
              child: LargeCard(
                definition: card,
                words: words,
                width: math.max(_wholeWidth, box.maxWidth),
              ),
            ),
          ),
        ),
      );
    }
    final sleeve = LookScope.of(context).side(isMine: isMine).sleeve;
    final (back, onBack) = context.isInk
        ? (colors.brandSoft, colors.brand)
        : (colors.leafSoft, colors.leaf);
    final plainBack = Icon(RealmIcons.sailboat, size: 20, color: onBack);
    return Container(
      clipBehavior: .antiAlias,
      foregroundDecoration: BoxDecoration(
        borderRadius: corners,
        border: Border.all(
          color: isMarked ? colors.brand : colors.lineStrong,
          width: isMarked ? 2 : 1,
        ),
      ),
      decoration: BoxDecoration(color: back, borderRadius: corners),
      child: sleeve == null
          ? plainBack
          : DesignPaint(
              design: sleeve,
              kind: .sleeve,
              fallback: Center(child: plainBack),
            ),
    );
  }
}

/// A small pile of cards with its name and count, such as the deck.
class const CardPile({
  required final String label,
  required final int count,

  /// What the game calls its parts.
  required final GameWords words,

  /// The room for it. It takes as much of it as a whole card can fill.
  required final double width,
  required final double height,

  /// The card that lies open on top. A card back if null.
  final CardDefinition? top,

  /// Whether it belongs to the side at the bottom of the table.
  final bool isMine = true,

  /// Opens the pile, where that is allowed.
  final VoidCallback? onPressed,
  super.key,
}) extends StatelessWidget {
  /// How far the cards below the top one stick out.
  static const _below = 4.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corners = BorderRadius.circular(8);
    final face = count == 0
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: colors.sunken,
              borderRadius: corners,
              border: Border.all(color: colors.line),
            ),
          )
        : CardFace(card: top, isMine: isMine, words: words);
    // The picture of a card is never cut off to fill the room.
    final faceWidth = math.min(
      width - _below,
      (height - _below) / BoardCardTile.ratio,
    );
    final pile = SizedBox(
      width: faceWidth + _below,
      height: faceWidth * BoardCardTile.ratio + _below,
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
            padding: const EdgeInsets.only(right: _below, bottom: _below),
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

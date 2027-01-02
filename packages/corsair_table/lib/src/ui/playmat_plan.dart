import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'card_tile.dart';

/// Where everything is on a page with two playmats: the hand in a column on the
/// left, the two mats, one above the other, and the log in a column on the
/// right. It depends only on the size of the page, never on what is in play.
///
/// The mat at the top is the one at the bottom turned around, as for two people
/// who sit across from each other.
@immutable
class const PlaymatPlan._({
  /// How wide the two columns beside the mats are.
  required final double left,
  required final double right,

  /// The room for one mat, with the line around it.
  required final Size board,
  required final double cardWidth,

  /// The room between two places beside each other, and between two rows.
  required final double across,
  required final double down,

  /// How high the row with the Energy is.
  required final double energyHeight,

  /// How many places a row has, and how many of them are for Characters.
  required final int columns,
  required final int places,
}) {
  /// What a mat leaves of its room, and how far its places are from its edge.
  static const _margin = 3.0;
  static const _inside = 7.0;

  /// How round a mat is.
  static const corners = BorderRadius.all(Radius.circular(14));

  /// What the hand and the log need at least.
  static const _leastLeft = 230.0;
  static const _leastRight = 250.0;

  /// Life is so much wider than a card.
  static const _lifeShare = 1.3;

  /// Finds the largest cards for a [page] on which each side has [places] for
  /// Characters, or `null` if there is too little room for two mats. What is
  /// [above] the table is not for it.
  static PlaymatPlan? fit(
    Size page, {
    required double textScale,
    required int places,
    double above = 0,
  }) {
    // The Leader, the Stage, and the deck need a row, too.
    final columns = math.max(places, 5);
    final right = (page.width * 0.19).clamp(_leastRight, 420.0);
    final height = (page.height - above) / 2;
    final inside = height - 2 * (_margin + _inside);
    final label = labelHeight * textScale;
    // Two rows of cards, and Energy that is a little smaller.
    final byHeight =
        (inside - label - 2 * 6) / (2 + _energyShare) / BoardCardTile.ratio;
    const edges = 2 * (_margin + _inside);
    final byWidth =
        (page.width - right - _leastLeft - edges - columns * 6) /
        (_lifeShare + columns);
    final card = math.min(byHeight, byWidth).floorToDouble();
    if (card < 60 * textScale) return null;
    final cardHeight = BoardCardTile.heightFor(card);
    final cards = edges + (_lifeShare + columns) * card;
    // A wide page has room for more air between the cards.
    final left = math.max(_leastLeft, page.width * 0.25);
    final across = ((page.width - right - left - cards) / columns).clamp(
      6.0,
      card * 0.2,
    );
    final energy = math.min(
      inside - 2 * cardHeight - 12,
      cardHeight * 0.7 + label,
    );
    final width = cards + columns * across;
    return PlaymatPlan._(
      left: page.width - right - width,
      right: right,
      board: Size(width, height),
      cardWidth: card,
      across: across,
      down: (inside - 2 * cardHeight - energy) / 2,
      energyHeight: energy,
      columns: columns,
      places: places,
    );
  }

  /// How high the line with the numbers of the Energy is.
  static const labelHeight = 20.0;

  /// How high a card of Energy is at least, beside one in play.
  static const _energyShare = 0.44;

  double get cardHeight => BoardCardTile.heightFor(cardWidth);

  /// How wide a card in the hand is: larger than in play where there is room,
  /// because it has to be read.
  double get handCardWidth => math
      .min(
        math.min(left * 0.3, cardWidth * 1.5),
        // The name of the player is above the hand.
        (board.height - 130) / BoardCardTile.ratio,
      )
      .clamp(56.0, 220.0)
      .floorToDouble();

  /// The mat itself, in its room.
  Rect get mat => (Offset.zero & board).deflate(_margin);

  Rect get _places => mat.deflate(_inside);

  double get _lifeWidth => cardWidth * _lifeShare;

  Size get _card => Size(cardWidth, cardHeight);

  /// The left edge of the place [index] in a row, counted from the left.
  double _column(int index) =>
      _places.left + _lifeWidth + across + index * (cardWidth + across);

  double get _secondRow => _places.top + cardHeight + down;

  double get _energyTop => _places.bottom - energyHeight;

  /// The places on the mat at the bottom. Those of the other one are
  /// [turned].
  Rect get life =>
      Rect.fromLTWH(_places.left, _places.top, _lifeWidth, cardHeight * 1.5);

  /// The place for the Character [index]. If there are fewer than the row has
  /// room for, they are in the middle of it.
  Rect spot(int index) =>
      Offset(
        _column(0) + (index + (columns - places) / 2) * (cardWidth + across),
        _places.top,
      ) &
      _card;

  Rect get leader => Offset(_column((columns - 1) ~/ 2), _secondRow) & _card;
  Rect get stage => Offset(_column(columns - 2), _secondRow) & _card;
  Rect get deck => Offset(_column(columns - 1), _secondRow) & _card;

  Rect get trash =>
      Rect.fromLTWH(_column(columns - 1), _energyTop, cardWidth, energyHeight);

  Rect get energyDeck => Rect.fromLTRB(
    _places.left,
    life.bottom + 6,
    _places.left + _lifeWidth,
    _places.bottom,
  );

  Rect get energy => Rect.fromLTRB(
    _column(0),
    _energyTop,
    trash.left - across,
    _places.bottom,
  );

  /// Where [place] is on the mat at the top.
  Rect turned(Rect place) => Rect.fromLTRB(
    board.width - place.right,
    board.height - place.bottom,
    board.width - place.left,
    board.height - place.top,
  );
}

/// Cuts what lies on the ground of both boards to the two mats of [plan].
class const PlaymatClipper(final PlaymatPlan plan) extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final mat = PlaymatPlan.corners.toRRect(plan.mat);
    return Path()
      ..addRRect(mat)
      ..addRRect(mat.shift(Offset(0, size.height / 2)));
  }

  @override
  bool shouldReclip(PlaymatClipper oldClipper) =>
      oldClipper.plan.board != plan.board;
}

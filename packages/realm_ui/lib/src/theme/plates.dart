import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'leaf.dart';

/// What everything in an app is made of.
enum RealmFinish {
  /// Leaves in a quiet forest: soft colors, thin lines, and round corners.
  leaf,

  /// Pages of a printed manga: ink, bright paper that was cut in a hurry, and
  /// the dots of cheap print.
  ink,
}

/// The kinds of things that have a shape of their own.
enum RealmPart {
  /// Buttons and fields.
  control,

  /// Chips, badges, and other small things.
  small,

  /// Cards.
  card,

  /// Dialogs and sheets.
  sheet;

  /// The corners of a leaf.
  BorderRadius get leaf => switch (this) {
    .control => Leaf.control,
    .small => Leaf.small,
    .card => Leaf.card,
    .sheet => Leaf.sheet,
  };

  /// The corners of a piece of paper.
  InkCut get cut => switch (this) {
    .control => InkCut.control,
    .small => InkCut.small,
    .card => InkCut.card,
    .sheet => InkCut.sheet,
  };
}

/// How far each corner of a piece of paper is from that of a rectangle, to the
/// right and down.
@immutable
class InkCut {
  /// Creates a cut from its four corners.
  const InkCut(this.topLeft, this.topRight, this.bottomRight, this.bottomLeft);

  /// Leans to the right by [lean] on both sides, like a panel of a manga page
  /// beside others. A side that is at the edge of the page can be straight.
  InkCut.panel(double lean, {bool left = true, bool right = true})
    : this(
        Offset(left ? lean : 0, 0),
        Offset(right ? lean : 0, 0),
        Offset(right ? -lean : 0, 0),
        Offset(left ? -lean : 0, 0),
      );

  /// Buttons and fields.
  static const control = InkCut(
    Offset(7, 1),
    Offset(1, -2),
    Offset(-7, 0),
    Offset(-1, 2),
  );

  /// Chips and badges.
  static const small = InkCut(
    Offset(5, 0),
    Offset(1, -1),
    Offset(-5, 0),
    Offset(-1, 1),
  );

  /// Cards.
  static const card = InkCut(
    Offset(1, 3),
    Offset(-1, -1),
    Offset(-5, -2),
    Offset(0, 1),
  );

  /// Dialogs and sheets.
  static const sheet = InkCut(
    Offset(10, 8),
    Offset(0, -4),
    Offset(-12, 0),
    Offset(-4, 6),
  );

  /// Nothing cut off.
  static const none = InkCut(.zero, .zero, .zero, .zero);

  /// Where the corner is.
  final Offset topLeft;

  /// Where the corner is.
  final Offset topRight;

  /// Where the corner is.
  final Offset bottomRight;

  /// Where the corner is.
  final Offset bottomLeft;

  /// The outline of a piece of paper in the place of [rect].
  Path pathIn(Rect rect) => Path()
    ..addPolygon([
      rect.topLeft + topLeft,
      rect.topRight + topRight,
      rect.bottomRight + bottomRight,
      rect.bottomLeft + bottomLeft,
    ], true);

  /// The one below it, which was cut as quickly and sticks out by about
  /// [reach].
  InkCut below(double reach) => InkCut(
    topLeft + Offset(-reach * 1.5, -reach * 0.7),
    topRight + Offset(reach * 1.2, -reach * 1.2),
    bottomRight + Offset(reach * 1.3, reach),
    bottomLeft + Offset(-reach, reach * 1.5),
  );

  @override
  bool operator ==(Object other) =>
      other is InkCut &&
      other.topLeft == topLeft &&
      other.topRight == topRight &&
      other.bottomRight == bottomRight &&
      other.bottomLeft == bottomLeft;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomRight, bottomLeft);
}

/// The outline of a piece of paper, for what is clipped.
class InkShape extends ShapeBorder {
  /// Creates the outline of [cut].
  const InkShape(this.cut);

  /// Where the corners are.
  final InkCut cut;

  @override
  EdgeInsetsGeometry get dimensions => .zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      cut.pathIn(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      cut.pathIn(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

/// A piece of paper with a line of ink around it, and maybe another one that
/// sticks out below it.
@immutable
class InkDecoration extends Decoration {
  /// Creates a piece of paper.
  const InkDecoration({
    required this.cut,
    this.color,
    this.gradient,
    this.line,
    this.width = 1,
    this.under,
    this.reach = 3,
    this.underCut,
    this.dots,
  });

  /// Where the corners are.
  final InkCut cut;

  /// The color of the paper.
  final Color? color;

  /// Instead of [color].
  final Gradient? gradient;

  /// The line around it.
  final Color? line;

  /// How thick [line] is.
  final double width;

  /// The color of the paper below this one.
  final Color? under;

  /// How far the paper below sticks out.
  final double reach;

  /// The corners of the paper below, if they do not come from [reach].
  final InkCut? underCut;

  /// The color of the dots in one corner, which get smaller towards the middle.
  final Color? dots;

  @override
  bool get isComplex => dots != null;

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) => cut.pathIn(rect);

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      (Offset.zero & size).contains(position);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _InkPainter(this);

  @override
  bool operator ==(Object other) =>
      other is InkDecoration &&
      other.cut == cut &&
      other.color == color &&
      other.gradient == gradient &&
      other.line == line &&
      other.width == width &&
      other.under == under &&
      other.reach == reach &&
      other.underCut == underCut &&
      other.dots == dots;

  @override
  int get hashCode => Object.hash(
    cut,
    color,
    gradient,
    line,
    width,
    under,
    reach,
    underCut,
    dots,
  );
}

class _InkPainter extends BoxPainter {
  _InkPainter(this.look);

  final InkDecoration look;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    final path = look.cut.pathIn(rect);
    if (look.under case final under?) {
      canvas.drawPath(
        (look.underCut ?? look.cut.below(look.reach)).pathIn(rect),
        Paint()..color = under,
      );
    }
    if (look.gradient case final gradient?) {
      canvas.drawPath(path, Paint()..shader = gradient.createShader(rect));
    } else if (look.color case final color?) {
      canvas.drawPath(path, Paint()..color = color);
    }
    if (look.dots case final dots?) {
      canvas
        ..save()
        ..clipPath(path);
      paintHalftone(canvas, rect, dots);
      canvas.restore();
    }
    if (look.line case final line?) {
      canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = .stroke
          ..strokeJoin = .miter
          ..strokeWidth = look.width,
      );
    }
  }
}

/// Cuts [child] at the edges of a plate. In ink, a finger may still touch all of
/// the box, also right beside a slanted edge.
class PlateClip extends SingleChildRenderObjectWidget {
  /// Cuts [child] to [shape].
  const PlateClip({required this.shape, required super.child, super.key});

  /// The edges.
  final ShapeBorder shape;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPlateClip(shape);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPlateClip).cutTo(shape);
  }
}

class _RenderPlateClip extends RenderClipPath {
  _RenderPlateClip(this._shape)
    : super(clipper: ShapeBorderClipper(shape: _shape));

  ShapeBorder _shape;

  void cutTo(ShapeBorder shape) {
    _shape = shape;
    clipper = ShapeBorderClipper(shape: shape);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_shape is! InkShape) return super.hitTest(result, position: position);
    if (!size.contains(position) ||
        !hitTestChildren(result, position: position)) {
      return false;
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}

/// The dots of cheap print, large in the lower right corner of [area] and gone
/// where [reach] of the way to the other corner is done.
void paintHalftone(
  Canvas canvas,
  Rect area,
  Color color, {
  double step = 9,
  double reach = 0.55,
}) {
  if (area.isEmpty) return;
  final length = (area.width + area.height) * reach;
  final sizes = <int, List<Offset>>{};
  var row = 0;
  for (var y = area.bottom; y > area.top - step; y -= step / 2, row++) {
    for (
      var x = area.right - (row.isOdd ? step / 2 : 0);
      x > area.left - step;
      x -= step
    ) {
      final far = (area.right - x + area.bottom - y) / length;
      if (far >= 1) break;
      sizes.putIfAbsent(((1 - far) * 8).ceil(), () => []).add(Offset(x, y));
    }
  }
  for (final MapEntry(key: size, value: dots) in sizes.entries) {
    canvas.drawPoints(
      PointMode.points,
      dots,
      Paint()
        ..color = color
        ..strokeCap = .round
        ..strokeWidth = step * 0.8 * size / 8,
    );
  }
}

/// Behind a page of ink: shards that fly in from the corners, with the dots of
/// cheap print on them.
class InkGroundPainter extends CustomPainter {
  /// Creates the ground.
  const InkGroundPainter({
    required this.color,
    required this.shard,
    required this.dots,
  });

  /// The page.
  final Color color;

  /// The shards.
  final Color shard;

  /// The dots.
  final Color dots;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final area = Offset.zero & size;
    canvas
      ..clipRect(area)
      ..drawRect(area, Paint()..color = color);
    final long = math.max(w, h);
    for (final (corners, strength) in [
      ([Offset(w * 0.52, h), Offset(w, h * 0.28), Offset(w, h)], 0.55),
      ([Offset(w * 0.7, h), Offset(w, h * 0.5), Offset(w, h)], 1.0),
      ([Offset.zero, Offset(w * 0.34, 0), Offset(0, h * 0.42)], 0.55),
    ]) {
      canvas.drawPath(
        Path()..addPolygon(corners, true),
        Paint()..color = shard.withValues(alpha: strength),
      );
    }
    paintHalftone(canvas, area, dots, step: long < 900 ? 10 : 14, reach: 0.34);
  }

  @override
  bool shouldRepaint(InkGroundPainter old) =>
      old.color != color || old.shard != shard || old.dots != dots;
}

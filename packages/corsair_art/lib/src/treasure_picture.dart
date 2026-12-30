import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'shape_painting.dart';

/// What a treasure looks like, cut out like a sticker. A rare one has a golden
/// edge. One that nobody has drawn gets an icon.
///
/// It says nothing to a screen reader, because its name is always beside it.
class const TreasurePicture(
  final Treasure treasure, {
  required final double size,

  /// Whether the player can have it now.
  final bool isOn = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (treasure.picture.isEmpty) {
      return SizedBox.square(
        dimension: size,
        child: Icon(
          treasure.isRare ? RealmIcons.sparkle : RealmIcons.package,
          size: size,
          color: !isOn
              ? colors.inkSoft
              : treasure.isRare
              ? colors.ember
              : colors.brand,
        ),
      );
    }
    return Opacity(
      opacity: isOn ? 1 : 0.5,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: TreasurePainter(treasure),
        ),
      ),
    );
  }
}

/// Paints the picture of a [treasure] with its edge.
class const TreasurePainter(final Treasure treasure) extends CustomPainter {
  /// How far the drawing and its edge reach from the middle.
  static const _reach = 1.24;

  static const _white = Color(0xFFFFFFFF);
  static const _gold = Color(0xFFF2B632);
  static const _dark = Color(0xFF2B2530);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 2 / _reach);
    // The light edge shows on dark pages, and the dark one on light pages.
    _paintEdge(canvas, treasure.isRare ? _gold : _white, 0.13);
    _paintEdge(canvas, _dark, 0.05);
    paintShapes(canvas, treasure.picture);
    canvas.restore();
  }

  void _paintEdge(Canvas canvas, Color color, double width) {
    for (final shape in treasure.picture) {
      if (shape.blur > 0) {
        continue;
      }
      final path = pathOf(shape);
      final line = Paint()
        ..color = color
        ..style = .stroke
        ..strokeWidth = shape.stroke + width * 2
        ..strokeCap = .round
        ..strokeJoin = .round;
      canvas.drawPath(path, line);
      if (shape.stroke == 0) {
        canvas.drawPath(path, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(TreasurePainter old) =>
      !identical(old.treasure.picture, treasure.picture) ||
      old.treasure.isRare != treasure.isRare;
}

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// Draws [shapes] where the square from -1 to 1 is the picture.
void paintShapes(Canvas canvas, List<PlaceShape> shapes) {
  for (final shape in shapes) {
    final paint = Paint()..color = Color(shape.color);
    if (shape.stroke > 0) {
      paint
        ..style = .stroke
        ..strokeWidth = shape.stroke
        ..strokeCap = .round
        ..strokeJoin = .round;
    }
    if (shape.blur > 0) {
      paint.maskFilter = .blur(.normal, shape.blur);
    }
    canvas.drawPath(pathOf(shape), paint);
  }
}

/// The map paints hundreds of shapes, again and again while it scrolls.
final _paths = Expando<Path>();

/// The outline of [shape].
Path pathOf(PlaceShape shape) => _paths[shape] ??= _pathOf(shape.path);

Path _pathOf(List<PathStep> steps) {
  final path = Path();
  for (final (:kind, points: p) in steps) {
    switch (kind) {
      case 'M':
        path.moveTo(p[0], p[1]);
      case 'L':
        path.lineTo(p[0], p[1]);
      case 'Q':
        path.quadraticBezierTo(p[0], p[1], p[2], p[3]);
      case 'C':
        path.cubicTo(p[0], p[1], p[2], p[3], p[4], p[5]);
      default:
        path.close();
    }
  }
  return path;
}

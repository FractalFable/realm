import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Brackets around the corners of a card that an effect has hit, until that is
/// done with it. They close in on it once and then stay, and leave its numbers
/// free. Only these say that the choice was made: the sign of a target is also on
/// cards that can still be chosen.
class const TargetBrackets({
  /// That of the card.
  required final double width,
  super.key,
}) extends StatelessWidget {
  /// The same in both themes, because the cards and playmats below it are, too.
  static const red = Color(0xFFFF1F1F);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        builder: (context, away, _) => CustomPaint(
          painter: _BracketsPainter(
            thickness: (width * 0.055).clamp(3, 8).toDouble(),
            away: away * width * 0.16,
          ),
        ),
      ),
    );
  }
}

class const _BracketsPainter({
  required final double thickness,

  /// How far they still are from their place.
  required final double away,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).inflate(thickness * 0.4 + away);
    final arm = math.min(size.width, size.height) * 0.26;
    final path = Path();
    for (final (corner, x, y) in [
      (box.topLeft, 1, 1),
      (box.topRight, -1, 1),
      (box.bottomRight, -1, -1),
      (box.bottomLeft, 1, -1),
    ]) {
      path
        ..moveTo(corner.dx, corner.dy + arm * y)
        ..lineTo(corner.dx, corner.dy)
        ..lineTo(corner.dx + arm * x, corner.dy);
    }
    final line = Paint()
      ..style = .stroke
      ..strokeJoin = .round
      ..strokeCap = .round;
    canvas
      // Dark below it, so that it is seen on every picture and playmat.
      ..drawPath(
        path,
        line
          ..color = const Color(0xE6000000)
          ..strokeWidth = thickness * 1.7,
      )
      ..drawPath(
        path,
        line
          ..color = TargetBrackets.red
          ..strokeWidth = thickness,
      );
  }

  @override
  bool shouldRepaint(_BracketsPainter old) =>
      old.thickness != thickness || old.away != away;
}

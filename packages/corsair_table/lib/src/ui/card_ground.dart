import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';

/// What a card lies on, and the light around it.
///
/// Not a `BoxShadow`: for a card that leans, a browser blurs that again in every
/// frame. See [Meshes].
class const CardGroundPainter({
  required final Color ground,

  /// The color of the light, which [isBright] if something can be done.
  required final Color light,
  required final bool isBright,

  /// The color of more light while the mouse pointer is on the card.
  required final Color? pointed,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final card = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.drawShadowAround(
      card,
      light,
      blur: isBright ? 10 : 2,
      spread: isBright ? 1 : 0,
    );
    if (pointed case final color?) {
      canvas.drawShadowAround(card, color, blur: 16, spread: 3);
    }
    canvas.drawRRect(card, Paint()..color = ground);
  }

  @override
  bool shouldRepaint(CardGroundPainter old) =>
      old.ground != ground ||
      old.light != light ||
      old.isBright != isBright ||
      old.pointed != pointed;
}

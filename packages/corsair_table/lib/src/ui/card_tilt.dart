import 'package:flutter/widgets.dart';

/// Leans [child] to the side while its card is rested, and makes it a little
/// smaller, so that it stays inside its place. Lying on its side, nobody could
/// read it. What lies on the card leans with it.
class const CardTilt({
  required final bool rested,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return AnimatedRotation(
      turns: rested ? 7 / 360 : 0.0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: rested ? 0.855 : 1,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: child,
      ),
    );
  }
}

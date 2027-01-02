import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// The ring in a card that the mouse pointer is on, in the color of a chosen
/// one, which has a sign, too. White would be lost on the white edge that many
/// cards have, and the line inside sets it off from a picture of its own color.
/// It leaves room for the border that says what can be done with the card.
class const PointerRing({
  /// That of the card.
  required final double width,
  required final double inset,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final thickness = (width * 0.028).clamp(3.0, 6.0);
    final corner = 10 - inset;
    return Padding(
      key: const ValueKey('corsair_tile_pointer_ring'),
      padding: EdgeInsets.all(inset),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(corner),
          border: Border.all(color: colors.ground, width: thickness + 1.5),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(corner),
            border: Border.all(color: colors.brand, width: thickness),
          ),
        ),
      ),
    );
  }
}

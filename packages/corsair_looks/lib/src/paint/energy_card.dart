import 'package:flutter/widgets.dart';

import '../look/player_look.dart';
import 'card_sign.dart';
import 'energy_pool_art.dart';

/// One Energy as a card: with the picture that the operator has for it, or
/// drawn with a piece of the pool that the player chose.
class const EnergyCard({
  required final EnergyGiving look,
  required final double width,
  super.key,
}) extends StatelessWidget {
  static double heightFor(double width) => width * 1.4;

  static BorderRadius cornersFor(double width) => .circular(width * 0.07);

  @override
  Widget build(BuildContext context) {
    final drawn = _drawn(context);
    return SizedBox(
      width: width,
      height: heightFor(width),
      child: ClipRRect(
        borderRadius: cornersFor(width),
        child: switch (EnergyPictureScope.maybeOf(context)) {
          final picture? => Image(
            image: picture,
            fit: .cover,
            excludeFromSemantics: true,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => drawn,
            frameBuilder: (_, child, frame, isThere) =>
                isThere || frame != null ? child : drawn,
          ),
          null => drawn,
        },
      ),
    );
  }

  Widget _drawn(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: MangaPen.white,
      borderRadius: cornersFor(width),
      border: Border.all(color: MangaPen.black, width: width * 0.04),
    ),
    child: Center(
      child: SizedBox.square(
        dimension: width * 0.72,
        child: EnergyPieceArt(look: look, index: 0),
      ),
    ),
  );
}

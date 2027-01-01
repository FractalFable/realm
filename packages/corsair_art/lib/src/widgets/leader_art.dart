import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../card_colors.dart';
import 'drawn_card.dart';

/// Draws the artwork of a card, or [fallback] while there is none to show.
/// [alignment] is the part that shows where the place is not as high as a card.
///
/// The app gives one to the features, because they cannot see the widgets of
/// the catalog.
typedef LeaderArtBuilder = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
  Alignment alignment,
);

/// The colors of [leader], or that of the brand if it is not known.
List<Color> leaderAccents(BuildContext context, CardDefinition? leader) {
  final RealmStyle(:colors, :brightness) = RealmStyle.of(context);
  final accents = [
    for (final color in CardColor.values)
      if (leader?.colors.contains(color) ?? false)
        cardColorAccent(color, brightness),
  ];
  return accents.isEmpty ? [colors.brand] : accents;
}

/// The surface with as much of [accent] as [strength] says, or less if the text
/// on it could not be read.
Color tintedSurface(RealmColors colors, Color accent, double strength) {
  for (var part = strength; part > 0; part -= 0.02) {
    final tinted = Color.lerp(colors.surface, accent, part)!;
    if ([
      colors.ink,
      colors.inkSoft,
      colors.leaf,
      colors.ember,
    ].every((ink) => RealmColors.contrast(ink, tinted) >= 4.6)) {
      return tinted;
    }
  }
  return colors.surface;
}

/// The artwork of a Leader, large enough that the frame of its card is cut.
class const LeaderArt({
  /// The Leader, if the cards are known.
  required final CardDefinition? leader,

  /// Draws the artwork.
  required final LeaderArtBuilder? art,
  super.key,
}) extends StatelessWidget {
  /// About where the faces are.
  static const _alignment = Alignment(0, -0.72);

  @override
  Widget build(BuildContext context) {
    final leader = this.leader;
    if (leader == null) return ColoredBox(color: context.colors.sunken);
    final fallback = CardFallbackArt(card: leader);
    return ClipRect(
      child: Transform.scale(
        scale: 1.16,
        child: art?.call(context, leader, fallback, _alignment) ?? fallback,
      ),
    );
  }
}

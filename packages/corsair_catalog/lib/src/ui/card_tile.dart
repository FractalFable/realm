import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_art.dart';
import 'card_frame.dart';

/// The whole picture of a card, to browse many of them. A card without one is
/// drawn, with its name, numbers, and text.
class const CorsairCardTile({
  /// The card to show.
  required final CardDefinition card,

  /// Has the address of the picture, and the words of the game.
  required final CardCatalog catalog,

  /// Opens the card.
  required final VoidCallback onTap,
  super.key,
}) extends StatelessWidget {
  static const _corners = BorderRadius.all(.circular(8));

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 120);
    final picture = ClipRRect(
      borderRadius: _corners,
      child: CorsairCardArt(
        card: card,
        catalog: catalog,
        // Calm, or a page of cards would flash its texts while it loads.
        loading: ColoredBox(
          color: Color.alphaBlend(
            cardColorAccent(card.colors.first, .light).withValues(alpha: 0.24),
            colors.surface,
          ),
          child: const SizedBox.expand(),
        ),
        fallback: CorsairCardFrame(
          card: card,
          catalog: catalog,
          compact: true,
          fillsHeight: true,
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        identifier: 'corsair_card_${card.id}',
        label: card.nameWithId,
        child: RealmPressable.builder(
          onPressed: onTap,
          builder: (context, states) {
            final isLit =
                states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused);
            return ExcludeSemantics(
              child: AnimatedScale(
                scale: isLit && !states.contains(WidgetState.pressed)
                    ? 1.03
                    : 1,
                duration: duration,
                child: DecoratedBox(
                  position: .foreground,
                  decoration: BoxDecoration(
                    borderRadius: _corners,
                    border: isLit
                        ? Border.all(color: colors.brand, width: 2)
                        : null,
                  ),
                  child: picture,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

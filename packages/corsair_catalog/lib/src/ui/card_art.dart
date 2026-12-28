import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

import 'card_picture_headers.dart';
import 'own_card_pictures.dart';

/// Only the artwork of [card]: the player's own picture, or else the one that
/// comes with the card.
///
/// Asks for a picture only where [CardCatalog.imageUriFor] allows one, and
/// shows [fallback] while it loads, when it fails, and when there is none.
class CorsairCardArt extends StatelessWidget {
  /// Creates the artwork of [card], as [catalog] knows it.
  const CorsairCardArt({
    required this.card,
    required this.catalog,
    required this.fallback,
    this.alignment = .topCenter,
    super.key,
  });

  /// The card to show.
  final CardDefinition card;

  /// The catalog with the address of the pictures.
  final CardCatalog? catalog;

  /// Shown instead of a picture.
  final Widget fallback;

  /// Which part shows where the place is not as high as a card.
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final original = _original(context);
    final own = OwnCardPictures.maybeOf(context)?.pictureOf(card);
    if (own == null) return original;
    return Image(
      image: own,
      fit: .cover,
      alignment: alignment,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => original,
      frameBuilder: (_, child, frame, isThere) =>
          isThere || frame != null ? child : fallback,
    );
  }

  Widget _original(BuildContext context) {
    final uri = catalog?.imageUriFor(card);
    if (uri == null) return fallback;
    return Image.network(
      uri.toString(),
      headers: CardPictureHeaders.of(context, uri),
      fit: .cover,
      alignment: alignment,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : fallback,
    );
  }
}

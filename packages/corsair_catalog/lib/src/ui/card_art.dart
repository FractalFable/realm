import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

import 'card_picture_headers.dart';
import 'own_card_pictures.dart';

/// The width of a card for each unit of its height.
const double cardAspectRatio = 480 / 670;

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
    this.fit = .cover,
    this.loading,
    this.tint,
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

  /// Whether a picture of another shape than its place is cut or gets a margin.
  final BoxFit fit;

  /// Shown while a picture loads, if that is not [fallback].
  final Widget? loading;

  /// Changes the color of a picture with [BlendMode.saturation], but not of the
  /// [fallback].
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final original = _original(context);
    final own = OwnCardPictures.maybeOf(context)?.pictureOf(card);
    if (own == null) return original;
    return Image(
      image: own,
      fit: fit,
      alignment: alignment,
      color: tint,
      colorBlendMode: tint == null ? null : .saturation,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => original,
      frameBuilder: (_, child, frame, isThere) =>
          isThere || frame != null ? child : loading ?? fallback,
    );
  }

  Widget _original(BuildContext context) {
    final uri = catalog?.imageUriFor(card);
    if (uri == null) return fallback;
    return Image.network(
      uri.toString(),
      headers: CardPictureHeaders.of(context, uri),
      fit: fit,
      alignment: alignment,
      color: tint,
      colorBlendMode: tint == null ? null : .saturation,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : loading ?? fallback,
    );
  }
}

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

import 'card_picture_headers.dart';

/// Only the artwork of [card], for cards that another package draws.
///
/// Asks for a picture only where [CardCatalog.imageUriFor] allows one, and
/// shows [fallback] while it loads, when it fails, and when there is none.
class CorsairCardArt extends StatelessWidget {
  /// Creates the artwork of [card], as [catalog] knows it.
  const CorsairCardArt({
    required this.card,
    required this.catalog,
    required this.fallback,
    super.key,
  });

  /// The card to show.
  final CardDefinition card;

  /// The catalog with the address of the pictures.
  final CardCatalog catalog;

  /// Shown instead of a picture.
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final uri = catalog.imageUriFor(card);
    if (uri == null) return fallback;
    return Image.network(
      uri.toString(),
      headers: CardPictureHeaders.of(context, uri),
      fit: .cover,
      alignment: .topCenter,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : fallback,
    );
  }
}

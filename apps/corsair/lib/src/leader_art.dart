import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';

/// Draws the pictures of the cards in [catalog] for features that show Leaders.
LeaderArtBuilder leaderArtOf(CardCatalog catalog) =>
    (_, card, fallback, alignment) => CorsairCardArt(
      card: card,
      catalog: catalog,
      fallback: fallback,
      alignment: alignment,
    );

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';

/// Draws the pictures of the cards in [catalog] for the lobby and the decks.
LobbyArtBuilder leaderArtOf(CardCatalog catalog) =>
    (_, card, fallback, alignment) => CorsairCardArt(
      card: card,
      catalog: catalog,
      fallback: fallback,
      alignment: alignment,
    );

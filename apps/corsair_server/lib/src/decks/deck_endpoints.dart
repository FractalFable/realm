import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'deck_service.dart';

/// Registers `/api/v1/decks` CRUD endpoints.
void registerDeckEndpoints(RelicApp app, DeckService decks, AuthService auth) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      listDecks,
      anyone,
      (_, current, _) async =>
          Ok(await decks.listDecks(current.details.accountId)),
    )
    ..handleAs(
      saveDeck,
      anyone,
      (_, current, body) => decks.saveDeck(current.details.accountId, body),
    )
    ..handleAs(
      deleteDeck,
      anyone,
      (_, current, body) =>
          decks.deleteDeck(current.details.accountId, body.id),
    );
}

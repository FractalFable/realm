import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../repositories/bot_deck_store.dart';
import '../solo_deck.dart';
import 'play_card.dart';

/// Lets the player turn off those of [decks] that the bot is not to get by
/// chance. [store] keeps each change at once.
///
/// Turn [hasOwnDecks] off if the decks of the player are not known yet.
Future<void> showBotDecksDialog(
  BuildContext context, {
  required List<SoloDeck> decks,
  required BotDeckStore store,
  required CardCatalog catalog,
  bool hasOwnDecks = true,
  LeaderArtBuilder? art,
}) => showDeckSwitches(
  context,
  name: 'corsair_bot_decks',
  title: 'Bot Decks',
  hint: [
    'Quick Solo Bot plays a random one of the decks that are on.',
    if (!hasOwnDecks)
      'Your own decks could not be loaded, so only starter decks are here.',
  ].join(' '),
  allOff: 'All decks are off, so the bot plays any of them.',
  decks: [
    for (final deck in decks)
      DeckChoice(
        value: deck,
        id: deck.id,
        name: deck.deck.name,
        leaderId: deck.deck.leaderId,
        mark: deck.isOwn ? const RealmTag(child: Text('Your deck')) : null,
      ),
  ],
  off: {
    for (final id in store.offAmong(decks))
      decks.firstWhere((deck) => deck.id == id),
  },
  onSwitched: store.turn,
  catalog: catalog,
  picture: (_, leader) => LeaderPicture(leader: leader, art: art),
);

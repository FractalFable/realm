import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'play_card.dart';
import 'solo_setup_dialog.dart';

/// Lets the player choose one of their saved [decks].
Future<SavedDeckDto?> showDeckPickerDialog(
  BuildContext context, {
  required List<SavedDeckDto> decks,
  required CardCatalog catalog,
  String? selectedId,
  LeaderArtBuilder? art,
}) => showDeckChoice(
  context,
  name: 'corsair_lobby_deck',
  title: 'Choose your deck',
  decks: [
    for (final deck in decks)
      DeckChoice(
        value: deck,
        id: deck.id,
        name: deck.name,
        leaderId: deck.leaderId,
      ),
  ],
  catalog: catalog,
  picture: (_, leader) => LeaderPicture(leader: leader, art: art),
  selected: decks.where((deck) => deck.id == selectedId).firstOrNull,
);

/// A field for one of [decks] in the setup of a match, which opens all of them
/// with a search.
class const SetupDeckField({
  /// Key and identifier of the field. Those of its decks begin with it.
  required final String name,

  /// Whose deck it is.
  required final String label,
  required final DeckList deck,
  required final List<DeckList> decks,

  /// Those of [decks] that the player has built.
  required final List<DeckList> ownDecks,
  required final CardCatalog catalog,
  required final LeaderArtBuilder? art,
  required final ValueChanged<DeckList> onChanged,

  /// What to call the choice, where [label] alone does not say whose deck it is.
  final String? title,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: RealmSelect(
      key: ValueKey(name),
      label: label,
      value: deck,
      options: [
        for (final deck in decks)
          RealmOption(value: deck, child: Text(soloDeckLabel(deck, ownDecks))),
      ],
      choose: () => showDeckChoice(
        context,
        name: name,
        title: title ?? label,
        decks: [
          for (final (index, deck) in decks.indexed)
            DeckChoice(
              value: deck,
              id: '$index',
              name: deck.name,
              leaderId: deck.leaderId,
              mark: ownDecks.contains(deck)
                  ? const RealmTag(child: Text('Your deck'))
                  : null,
            ),
        ],
        catalog: catalog,
        picture: (_, leader) => LeaderPicture(leader: leader, art: art),
        selected: deck,
      ),
      onChanged: onChanged,
    ),
  );
}

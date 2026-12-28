import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'play_card.dart';

/// Shows [decks] with the pictures of their Leaders, and returns the one that
/// the player takes.
Future<SavedDeckDto?> showDeckPickerDialog(
  BuildContext context, {
  required List<SavedDeckDto> decks,
  required CardCatalog catalog,
  String? selectedId,
  LobbyArtBuilder? art,
}) => showRealmDialog<SavedDeckDto>(
  context: context,
  builder: (context) => RealmDialog(
    key: const ValueKey('corsair_lobby_deck_picker'),
    maxWidth: 860,
    fillsWidth: true,
    title: const Text('Choose your deck'),
    content: LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final least = MediaQuery.textScalerOf(context).scale(300);
        final columns = (constraints.maxWidth / least).floor().clamp(1, 2);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final deck in decks)
              SizedBox(
                width: width,
                child: Semantics(
                  identifier: 'corsair_lobby_deck_${deck.id}',
                  child: RealmCard(
                    key: ValueKey('corsair_lobby_deck_${deck.id}'),
                    selected: deck.id == selectedId,
                    onPressed: () => Navigator.of(context).pop(deck),
                    child: _DeckRow(deck: deck, catalog: catalog, art: art),
                  ),
                ),
              ),
          ],
        );
      },
    ),
    actions: [
      RealmButton.quiet(
        key: const ValueKey('corsair_lobby_deck_picker_close'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
    ],
  ),
);

class const _DeckRow({
  required final SavedDeckDto deck,
  required final CardCatalog catalog,
  required final LobbyArtBuilder? art,
}) extends StatelessWidget {
  static const _pictureWidth = 104.0;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 104),
    child: Stack(
      alignment: .centerLeft,
      children: [
        // As high as the text, whatever the size of the file.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _pictureWidth,
          child: LeaderPicture(leader: catalog[deck.leaderId], art: art),
        ),
        Padding(
          padding: const .fromLTRB(_pictureWidth + 14, 10, 14, 10),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: 2,
            children: [
              Text(deck.name, style: context.texts.name),
              LeaderLine(
                deck: deck,
                leader: catalog[deck.leaderId],
                words: catalog.words,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

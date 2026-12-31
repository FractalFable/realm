import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_card_face.dart';
import 'deck_color_visuals.dart';

/// Shows all of [card], with its picture as large as there is room for.
Future<void> showDeckCardDetails(
  BuildContext context, {
  required CardDefinition card,
  required GameWords words,
  required List<String> traits,
  DeckArtBuilder? art,
}) => showRealmDialog<void>(
  context: context,
  builder: (context) {
    final RealmStyle(:texts) = RealmStyle.of(context);
    final keywords = keywordsBesideText(card, words);
    final facts = [
      words.cardType(card.type),
      if (card.colors.isNotEmpty) card.colors.map(cardColorLabel).join(' / '),
      if (card.life case final life?) '${words.life} $life',
      if (card.cost case final cost?) 'Cost $cost',
      if (card.power case final power?) 'Power $power',
      if (card.counter > 0) '${words.counter} +${card.counter}',
    ];
    final text = RealmSelectionArea(
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        spacing: 12,
        children: [
          Text(facts.join(' • '), style: texts.small),
          if (keywords.isNotEmpty || traits.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final keyword in keywords)
                  KeywordSign(keyword, style: texts.body),
                for (final trait in traits) RealmTag(child: Text(trait)),
              ],
            ),
          if (card.effectText.trim() case final text when text.isNotEmpty)
            EffectText(text, words: words, style: texts.body),
          if (card.triggerText.trim().isNotEmpty)
            TriggerText(card.triggerText, words: words, style: texts.body),
        ],
      ),
    );
    return RealmDialog(
      key: const ValueKey('corsair_decks_card_details'),
      title: RealmSelectionArea(child: Text(card.nameWithId)),
      maxWidth: 760,
      // Without pictures, a drawn card would only repeat the text.
      content: art == null
          ? text
          : _PictureBeside(
              picture: DeckCardFace(card: card, art: art, words: words),
              text: text,
            ),
      actions: [
        Semantics(
          identifier: 'corsair_decks_card_details_close',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_card_details_close'),
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    );
  },
);

/// A card beside its text, or above it where there is little room.
class _PictureBeside extends StatelessWidget {
  const _PictureBeside({required this.picture, required this.text});

  final Widget picture;
  final Widget text;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    if (screen.width < 360 + 260 * scale) {
      return Column(
        mainAxisSize: .min,
        spacing: 16,
        children: [
          SizedBox(width: 240, child: picture),
          Align(alignment: .centerStart, child: text),
        ],
      );
    }
    return Row(
      crossAxisAlignment: .start,
      spacing: 20,
      children: [
        SizedBox(width: 300, child: picture),
        Expanded(child: text),
      ],
    );
  }
}

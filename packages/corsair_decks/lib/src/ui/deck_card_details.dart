import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_color_visuals.dart';

/// Shows all of [card], also what a tile in the pool has no room for.
Future<void> showDeckCardDetails(
  BuildContext context, {
  required CardDefinition card,
  required List<String> traits,
  required String triggerLine,
}) => showRealmDialog<void>(
  context: context,
  builder: (context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final facts = [
      card.id,
      cardTypeLabel(card.type),
      if (card.colors.isNotEmpty) card.colors.map(cardColorLabel).join(' / '),
      if (card.cost case final cost?) 'Cost $cost',
      if (card.power case final power?) 'Power $power',
      if (card.counter > 0) 'Counter +${card.counter}',
    ];
    return RealmDialog(
      key: const ValueKey('corsair_decks_card_details'),
      title: Text(card.name),
      content: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        spacing: 12,
        children: [
          Text(facts.join(' • '), style: texts.small),
          if (card.keywords.isNotEmpty || traits.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final keyword in card.keywords)
                  RealmTag(
                    tone: .brand,
                    child: Text(cardKeywordLabel(keyword)),
                  ),
                for (final trait in traits) RealmTag(child: Text(trait)),
              ],
            ),
          if (card.effectText.trim() case final text when text.isNotEmpty)
            Text(text),
          if (triggerLine.isNotEmpty)
            Text(triggerLine, style: TextStyle(color: colors.ember)),
        ],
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

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_color_visuals.dart';

/// Draws the picture of a card, or [fallback] while there is none to show.
/// [alignment] is the part that shows where the place is not as high as a card.
///
/// The app gives one to the deck builder, because this package cannot see the
/// catalog's widgets.
typedef DeckArtBuilder = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
  Alignment alignment,
);

/// The width of a card divided by its height.
const double deckCardShape = 480 / 670;

/// The corners of a card.
final BorderRadius deckCardCorners = .circular(8);

/// What a screen reader says for [card].
String deckCardSummary(CardDefinition card, GameWords words) => [
  card.nameWithId,
  words.cardType(card.type),
  if (card.life case final life?) '${words.life} $life',
  if (card.cost case final cost?) 'Cost $cost',
  if (card.power case final power?) 'Power $power',
  if (card.counter > 0) '${words.counter} +${card.counter}',
].join(', ');

/// All of [card] in the shape of a card: its picture, or else what is printed
/// on it as text.
class DeckCardFace extends StatelessWidget {
  /// Creates the face of [card].
  const DeckCardFace({
    required this.card,
    required this.art,
    required this.words,
    super.key,
    this.isSmall = false,
    this.keyPrefix = 'corsair_decks_face',
  });

  /// The card to show.
  final CardDefinition card;

  /// Draws the picture.
  final DeckArtBuilder? art;

  /// What the game calls its parts.
  final GameWords words;

  /// Whether there is only room for the most important text.
  final bool isSmall;

  /// The start of the keys.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final drawn = _DrawnCard(
      card: card,
      words: words,
      isSmall: isSmall,
      keyPrefix: keyPrefix,
    );
    return AspectRatio(
      aspectRatio: deckCardShape,
      child: ClipRRect(
        borderRadius: deckCardCorners,
        child: art?.call(context, card, drawn, .topCenter) ?? drawn,
      ),
    );
  }
}

/// Stands in for a picture.
class _DrawnCard extends StatelessWidget {
  const _DrawnCard({
    required this.card,
    required this.words,
    required this.isSmall,
    required this.keyPrefix,
  });

  final CardDefinition card;
  final GameWords words;
  final bool isSmall;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final accents = [
      for (final color in CardColor.values)
        if (card.colors.contains(color)) cardColorAccent(color, brightness),
    ];
    final effect = card.effectText.trim();
    final trigger = deckTriggerLine(card, words);
    final number = card.cost ?? card.life;
    return ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          SizedBox(
            key: ValueKey('${keyPrefix}_accent_${card.id}'),
            height: 6,
            child: Row(
              crossAxisAlignment: .stretch,
              children: [
                for (final accent in accents)
                  Expanded(child: ColoredBox(color: accent)),
              ],
            ),
          ),
          Expanded(
            child: ClipRect(
              // Large text may need more room than a card has. A tap shows it.
              child: OverflowBox(
                alignment: .topLeft,
                minHeight: 0,
                maxHeight: .infinity,
                child: Padding(
                  padding: const .fromLTRB(8, 4, 8, 8),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    mainAxisSize: .min,
                    spacing: 4,
                    children: [
                      Wrap(
                        alignment: .spaceBetween,
                        crossAxisAlignment: .center,
                        children: [
                          Text(
                            number == null ? '–' : '$number',
                            key: ValueKey('${keyPrefix}_cost_${card.id}'),
                            style: texts.figure,
                          ),
                          if (card.power case final power?)
                            Text(
                              '$power',
                              key: ValueKey('${keyPrefix}_power_${card.id}'),
                              style: texts.label,
                            ),
                        ],
                      ),
                      Text(
                        card.name,
                        style: isSmall
                            ? texts.small.copyWith(color: colors.ink)
                            : texts.name,
                        maxLines: 3,
                        overflow: .ellipsis,
                      ),
                      Text(
                        isSmall
                            ? card.printedId
                            : '${card.printedId} • ${words.cardType(card.type)}',
                        style: texts.tiny,
                      ),
                      if (!isSmall) ...[
                        if (card.counter > 0)
                          Text(
                            '${words.counter} +${card.counter}',
                            style: texts.tiny,
                          ),
                        if (effect.isNotEmpty)
                          Text(
                            effect,
                            style: texts.tiny,
                            maxLines: 5,
                            overflow: .ellipsis,
                          ),
                        if (trigger.isNotEmpty)
                          Text(
                            trigger,
                            style: texts.tiny.copyWith(color: colors.ember),
                            maxLines: 2,
                            overflow: .ellipsis,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the trigger of [card] does, with the word for it in front, or nothing.
String deckTriggerLine(CardDefinition card, GameWords words) {
  final text = card.triggerText.trim();
  final label = '[${words.trigger}]';
  return text.isEmpty || text.toLowerCase().startsWith(label.toLowerCase())
      ? text
      : '$label $text';
}

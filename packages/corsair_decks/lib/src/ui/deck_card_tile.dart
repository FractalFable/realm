import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_color_visuals.dart';

/// Self-contained card tile rendered directly from [CardDefinition] with
/// quantity controls for adding or removing copies from the active deck.
class DeckCardTile extends StatelessWidget {
  /// Creates a card tile for [card].
  const DeckCardTile({
    required this.card,
    required this.count,
    required this.maxCopies,
    required this.onAdd,
    required this.onRemove,
    super.key,
    this.keyPrefix = 'corsair_decks_pool',
  });

  /// Card metadata from the active catalog.
  final CardDefinition card;

  /// Copies of this exact printing currently in the deck.
  final int count;

  /// Maximum legal copies allowed for [CardDefinition.baseCardId].
  final int maxCopies;

  /// Callback invoked when the user taps the `+` button.
  final VoidCallback onAdd;

  /// Callback invoked when the user taps the `-` button.
  final VoidCallback onRemove;

  /// Prefix for child widget [ValueKey]s so pool tiles and deck rows stay
  /// uniquely addressable.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final accent = cardColorAccent(card.colors.first, brightness);
    final stats = <String>[
      if (card.cost case final cost?) 'Cost $cost',
      if (card.power case final power?) 'Power $power',
      if (card.counter > 0) 'Counter +${card.counter}',
    ];
    final keywords = [
      for (final keyword in card.keywords) cardKeywordLabel(keyword),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: count > 0 ? colors.raised : colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: count > 0 ? colors.brand : colors.line),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            ExcludeSemantics(
              child: SizedBox(
                width: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(11),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: MergeSemantics(
                        child: Column(
                          crossAxisAlignment: .start,
                          mainAxisSize: .min,
                          spacing: 4,
                          children: [
                            Row(
                              spacing: 6,
                              children: [
                                for (final color in card.colors)
                                  CardColorDot(color: color),
                                Expanded(
                                  child: Text(
                                    card.name,
                                    style: texts.name,
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${card.id} • ${cardTypeLabel(card.type)}'
                              '${stats.isEmpty ? '' : ' • ${stats.join(' • ')}'}',
                              style: texts.small.copyWith(
                                color: colors.inkSoft,
                              ),
                            ),
                            if (keywords.isNotEmpty)
                              Text(
                                keywords.join(' · '),
                                style: texts.tiny.copyWith(color: colors.brand),
                              ),
                            if (card.effectText.trim().isNotEmpty)
                              Text(
                                card.effectText,
                                style: texts.small.copyWith(
                                  color: colors.inkSoft,
                                ),
                                maxLines: 2,
                                overflow: .ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: .min,
                      children: [
                        Semantics(
                          identifier: '${keyPrefix}_remove_${card.id}',
                          child: RealmIconButton(
                            key: ValueKey('${keyPrefix}_remove_${card.id}'),
                            tooltip: 'Remove ${card.name}',
                            onPressed: count > 0 ? onRemove : null,
                            icon: const Icon(RealmIcons.minusCircle),
                          ),
                        ),
                        SizedBox(
                          width: 34,
                          child: Text(
                            '$count/$maxCopies',
                            key: ValueKey('${keyPrefix}_count_${card.id}'),
                            textAlign: .center,
                            style: texts.label,
                          ),
                        ),
                        Semantics(
                          identifier: '${keyPrefix}_add_${card.id}',
                          child: RealmIconButton(
                            key: ValueKey('${keyPrefix}_add_${card.id}'),
                            tooltip: 'Add ${card.name}',
                            onPressed: onAdd,
                            icon: const Icon(RealmIcons.plusCircle),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:corsair_core/corsair_core.dart';
import 'package:material_ui/material_ui.dart';

import 'deck_color_visuals.dart';

/// Aggregated deck composition counts beyond the Energy cost curve.
@immutable
class DeckStats {
  /// Creates an immutable [DeckStats] summary.
  DeckStats({
    required Map<CardColor, int> colorCounts,
    required Map<CardType, int> typeCounts,
    required Map<int, int> counterCounts,
    required this.triggerCount,
    required this.totalCards,
  }) : colorCounts = Map.unmodifiable(colorCounts),
       typeCounts = Map.unmodifiable(typeCounts),
       counterCounts = Map.unmodifiable(counterCounts);

  /// Card counts grouped by [CardColor] (dual-color cards count under each).
  final Map<CardColor, int> colorCounts;

  /// Card counts grouped by main-deck [CardType].
  final Map<CardType, int> typeCounts;

  /// Card counts grouped by printed counter value (`0`, `1000`, `2000`, etc.).
  final Map<int, int> counterCounts;

  /// Total copies carrying a Life Trigger text or `lifeTrigger` ability.
  final int triggerCount;

  /// Total resolved main-deck cards counted.
  final int totalCards;
}

/// Computes color, type, counter-value, and trigger statistics for [entries].
DeckStats computeDeckStats(List<DeckEntry> entries, CardCatalog catalog) {
  final colors = <CardColor, int>{};
  final types = <CardType, int>{};
  final counters = <int, int>{};
  var triggers = 0;
  var total = 0;

  for (final entry in entries) {
    final card = catalog[entry.cardId];
    if (card == null) {
      continue;
    }
    total += entry.count;
    for (final color in card.colors) {
      colors[color] = (colors[color] ?? 0) + entry.count;
    }
    types[card.type] = (types[card.type] ?? 0) + entry.count;
    counters[card.counter] = (counters[card.counter] ?? 0) + entry.count;
    final hasTrigger =
        card.triggerText.trim().isNotEmpty ||
        card.abilities.any((a) => a.trigger == .lifeTrigger);
    if (hasTrigger) {
      triggers += entry.count;
    }
  }

  return DeckStats(
    colorCounts: colors,
    typeCounts: types,
    counterCounts: counters,
    triggerCount: triggers,
    totalCards: total,
  );
}

/// Compact summary panel showing color, type, counter, and trigger breakdowns.
class DeckStatsPanel extends StatelessWidget {
  /// Creates a [DeckStatsPanel] from precomputed [stats].
  const DeckStatsPanel({required this.stats, super.key});

  /// Aggregated deck statistics to render.
  final DeckStats stats;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final counterKeys = stats.counterCounts.keys.toList()..sort();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 8,
          children: [
            Row(
              mainAxisAlignment: .spaceBetween,
              children: [
                Text('Deck Stats', style: textTheme.titleSmall),
                Semantics(
                  identifier: 'corsair_decks_trigger_count',
                  child: Text(
                    'Triggers: ${stats.triggerCount}',
                    key: const ValueKey('corsair_decks_trigger_count'),
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final type in const [
                  CardType.character,
                  CardType.event,
                  CardType.stage,
                ])
                  Text(
                    '${cardTypeLabel(type)}: ${stats.typeCounts[type] ?? 0}',
                    key: ValueKey('corsair_decks_stat_type_${type.name}'),
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            if (stats.colorCounts.isNotEmpty)
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  for (final color in CardColor.values)
                    if ((stats.colorCounts[color] ?? 0) > 0)
                      Row(
                        mainAxisSize: .min,
                        spacing: 4,
                        children: [
                          CardColorDot(color: color, size: 10),
                          Text(
                            '${cardColorLabel(color)} '
                            '${stats.colorCounts[color]}',
                            key: ValueKey(
                              'corsair_decks_stat_color_${color.name}',
                            ),
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                ],
              ),
            if (counterKeys.isNotEmpty)
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  for (final value in counterKeys)
                    Text(
                      value == 0
                          ? 'No Counter: ${stats.counterCounts[value]}'
                          : '+$value Counter: ${stats.counterCounts[value]}',
                      key: ValueKey('corsair_decks_stat_counter_$value'),
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

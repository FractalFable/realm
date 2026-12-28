import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_color_visuals.dart';

/// Aggregated deck composition counts and summary metrics beyond the Energy
/// cost curve.
@immutable
class DeckStats {
  /// Creates an immutable [DeckStats] summary.
  DeckStats({
    required Map<CardColor, int> colorCounts,
    required Map<CardType, int> typeCounts,
    required Map<int, int> counterCounts,
    required this.triggerCount,
    required this.totalCards,
    this.averageCost = 0,
    this.averageCharacterPower = 0,
    this.totalCounterValue = 0,
    int? counterableCount,
    int? nonCounterCount,
    Map<CardKeyword, int> keywordCounts = const {},
    Map<String, int> traitCounts = const {},
  }) : colorCounts = Map.unmodifiable(colorCounts),
       typeCounts = Map.unmodifiable(typeCounts),
       counterCounts = Map.unmodifiable(counterCounts),
       counterableCount =
           counterableCount ??
           counterCounts.entries
               .where((entry) => entry.key > 0)
               .fold(0, (sum, entry) => sum + entry.value),
       nonCounterCount = nonCounterCount ?? (counterCounts[0] ?? 0),
       keywordCounts = Map.unmodifiable(keywordCounts),
       traitCounts = Map.unmodifiable(traitCounts);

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

  /// Average Energy cost across costed main-deck cards.
  final double averageCost;

  /// Average printed power across main-deck Character cards.
  final double averageCharacterPower;

  /// Sum of printed counter values across all counted main-deck copies.
  final int totalCounterValue;

  /// Number of main-deck copies with a counter value greater than `0`.
  final int counterableCount;

  /// Number of main-deck copies with a counter value of `0`.
  final int nonCounterCount;

  /// Card counts grouped by printed [CardKeyword].
  final Map<CardKeyword, int> keywordCounts;

  /// Card counts grouped by printed trait label.
  final Map<String, int> traitCounts;

  /// Fraction of [totalCards] with a counter value greater than `0`.
  double get counterableRatio =>
      totalCards == 0 ? 0 : counterableCount / totalCards;

  /// Fraction of [totalCards] with no counter value (`0`).
  double get nonCounterRatio =>
      totalCards == 0 ? 0 : nonCounterCount / totalCards;

  /// Whether at least 40% of [totalCards] lack counter value.
  bool get hasHighNonCounterShare =>
      totalCards > 0 && nonCounterCount * 5 >= totalCards * 2;

  /// Returns up to [limit] traits ordered by descending count, then name.
  List<MapEntry<String, int>> topTraits({int limit = 6}) {
    if (limit <= 0 || traitCounts.isEmpty) {
      return const [];
    }
    final sorted = traitCounts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) {
          return byCount;
        }
        final byLower = a.key.toLowerCase().compareTo(b.key.toLowerCase());
        return byLower != 0 ? byLower : a.key.compareTo(b.key);
      });
    return sorted.take(limit).toList(growable: false);
  }
}

/// Computes color, type, counter-value, trigger, cost, power, keyword, and
/// trait statistics for [entries].
DeckStats computeDeckStats(List<DeckEntry> entries, CardCatalog catalog) {
  final colors = <CardColor, int>{};
  final types = <CardType, int>{};
  final counters = <int, int>{};
  final keywords = <CardKeyword, int>{};
  final traits = <String, int>{};
  var triggers = 0;
  var total = 0;
  var costSum = 0;
  var costedCards = 0;
  var characterPowerSum = 0;
  var poweredCharacters = 0;
  var totalCounterValue = 0;
  var counterableCount = 0;
  var nonCounterCount = 0;

  for (final entry in entries) {
    if (entry.count <= 0) {
      continue;
    }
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
    totalCounterValue += card.counter * entry.count;
    if (card.counter > 0) {
      counterableCount += entry.count;
    } else {
      nonCounterCount += entry.count;
    }
    if (card.cost case final cost?) {
      costSum += cost * entry.count;
      costedCards += entry.count;
    }
    if (card.type == .character && card.power != null) {
      characterPowerSum += card.power! * entry.count;
      poweredCharacters += entry.count;
    }
    for (final keyword in card.keywords) {
      keywords[keyword] = (keywords[keyword] ?? 0) + entry.count;
    }
    final seenTraits = <String>{};
    for (final rawTrait in card.traits) {
      final trait = rawTrait.trim();
      if (trait.isNotEmpty && seenTraits.add(trait)) {
        traits[trait] = (traits[trait] ?? 0) + entry.count;
      }
    }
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
    averageCost: costedCards == 0 ? 0 : costSum / costedCards,
    averageCharacterPower: poweredCharacters == 0
        ? 0
        : characterPowerSum / poweredCharacters,
    totalCounterValue: totalCounterValue,
    counterableCount: counterableCount,
    nonCounterCount: nonCounterCount,
    keywordCounts: keywords,
    traitCounts: traits,
  );
}

const _mainDeckTypes = [CardType.character, CardType.event, CardType.stage];

/// Compact summary panel showing composition, color, counter, trigger,
/// keyword, and trait breakdowns.
class DeckStatsPanel extends StatelessWidget {
  /// Creates a [DeckStatsPanel] from precomputed [stats].
  const DeckStatsPanel({
    required this.stats,
    this.words = const GameWords(),
    super.key,
  });

  /// What the game calls its parts.
  final GameWords words;

  /// Aggregated deck statistics to render.
  final DeckStats stats;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final counterKeys = stats.counterCounts.keys.toList()..sort();
    final mainDeckTypeTotal = _mainDeckTypes.fold<int>(
      0,
      (sum, type) => sum + (stats.typeCounts[type] ?? 0),
    );
    final hasColors = stats.colorCounts.values.any((count) => count > 0);
    final sortedKeywords =
        stats.keywordCounts.entries.where((entry) => entry.value > 0).toList()
          ..sort((a, b) {
            final byCount = b.value.compareTo(a.value);
            return byCount != 0 ? byCount : a.key.index.compareTo(b.key.index);
          });
    final topTraits = stats.topTraits();
    final traitOverflow = stats.traitCounts.length - topTraits.length;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(child: Text('Deck Stats', style: texts.name)),
                Semantics(
                  identifier: 'corsair_decks_trigger_count',
                  child: RealmTag(
                    key: const ValueKey('corsair_decks_trigger_count'),
                    tone: stats.triggerCount > 0 ? .brand : .calm,
                    child: Text('${words.triggers}: ${stats.triggerCount}'),
                  ),
                ),
              ],
            ),
            if (stats.totalCards == 0)
              Text(
                'Add cards to see composition, '
                '${words.counter.toLowerCase()} mix, keywords, and traits.',
                key: const ValueKey('corsair_decks_stats_empty'),
                style: texts.small.copyWith(color: colors.inkSoft),
              )
            else ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  RealmTag(
                    key: const ValueKey('corsair_decks_stat_avg_cost'),
                    child: Text(
                      'Avg Cost ${stats.averageCost.toStringAsFixed(1)}',
                    ),
                  ),
                  if (stats.averageCharacterPower > 0)
                    RealmTag(
                      key: const ValueKey('corsair_decks_stat_avg_power'),
                      child: Text(
                        'Avg Power ${stats.averageCharacterPower.round()}',
                      ),
                    ),
                  RealmTag(
                    key: const ValueKey('corsair_decks_stat_counter_summary'),
                    tone: stats.hasHighNonCounterShare ? .attention : .calm,
                    child: Text(
                      'With ${words.counter} ${(stats.counterableRatio * 100).round()}% '
                      '(+${stats.totalCounterValue})',
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: .stretch,
                spacing: 6,
                children: [
                  Text(
                    'Composition',
                    style: texts.tiny.copyWith(color: colors.inkSoft),
                  ),
                  if (mainDeckTypeTotal > 0)
                    _TypeCompositionBar(
                      key: const ValueKey('corsair_decks_stat_type_bar'),
                      typeCounts: stats.typeCounts,
                      colors: colors,
                    ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final type in _mainDeckTypes)
                        _TypeLegendItem(
                          words: words,
                          type: type,
                          count: stats.typeCounts[type] ?? 0,
                          dotColor: _typeSegmentColor(type, colors),
                        ),
                    ],
                  ),
                ],
              ),
              if (hasColors)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final color in CardColor.values)
                      if ((stats.colorCounts[color] ?? 0) > 0)
                        RealmTag(
                          icon: CardColorDot(color: color, size: 10),
                          child: Text(
                            '${cardColorLabel(color)} '
                            '${stats.colorCounts[color]}',
                            key: ValueKey(
                              'corsair_decks_stat_color_${color.name}',
                            ),
                          ),
                        ),
                  ],
                ),
              if (counterKeys.isNotEmpty)
                Column(
                  crossAxisAlignment: .stretch,
                  spacing: 6,
                  children: [
                    Text(
                      '${words.counter} Mix',
                      style: texts.tiny.copyWith(color: colors.inkSoft),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final value in counterKeys)
                          RealmTag(
                            tone: _counterTone(
                              value,
                              highNonCounter: stats.hasHighNonCounterShare,
                            ),
                            child: Text(
                              value == 0
                                  ? 'No ${words.counter}: ${stats.counterCounts[value]}'
                                  : '+$value ${words.counter}: '
                                        '${stats.counterCounts[value]}',
                              key: ValueKey(
                                'corsair_decks_stat_counter_$value',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              if (sortedKeywords.isNotEmpty)
                Column(
                  crossAxisAlignment: .stretch,
                  spacing: 6,
                  children: [
                    Text(
                      'Keywords',
                      style: texts.tiny.copyWith(color: colors.inkSoft),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in sortedKeywords)
                          RealmTag(
                            key: ValueKey(
                              'corsair_decks_stat_keyword_${entry.key.name}',
                            ),
                            child: Text(
                              '${words.keyword(entry.key)}: ${entry.value}',
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              if (topTraits.isNotEmpty)
                Column(
                  crossAxisAlignment: .stretch,
                  spacing: 6,
                  children: [
                    Text(
                      'Top Traits',
                      style: texts.tiny.copyWith(color: colors.inkSoft),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in topTraits)
                          RealmTag(
                            key: ValueKey(
                              'corsair_decks_stat_trait_${entry.key}',
                            ),
                            child: Text('${entry.key}: ${entry.value}'),
                          ),
                        if (traitOverflow > 0)
                          RealmTag(
                            key: const ValueKey(
                              'corsair_decks_stat_traits_more',
                            ),
                            child: Text('+$traitOverflow more'),
                          ),
                      ],
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

Color _typeSegmentColor(CardType type, RealmColors colors) => switch (type) {
  .character => colors.brand,
  .event => colors.leaf,
  .stage => colors.ember,
  .leader => colors.inkSoft,
};

RealmTone _counterTone(int value, {required bool highNonCounter}) {
  if (value == 0) {
    return highNonCounter ? .attention : .calm;
  }
  return value >= 2000 ? .good : .calm;
}

class _TypeCompositionBar extends StatelessWidget {
  const _TypeCompositionBar({
    required this.typeCounts,
    required this.colors,
    super.key,
  });

  final Map<CardType, int> typeCounts;
  final RealmColors colors;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: 8,
          child: Row(
            crossAxisAlignment: .stretch,
            children: [
              for (final type in _mainDeckTypes)
                if ((typeCounts[type] ?? 0) > 0)
                  Expanded(
                    flex: typeCounts[type]!,
                    child: ColoredBox(color: _typeSegmentColor(type, colors)),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypeLegendItem extends StatelessWidget {
  const _TypeLegendItem({
    required this.words,
    required this.type,
    required this.count,
    required this.dotColor,
  });

  final GameWords words;
  final CardType type;
  final int count;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Row(
      mainAxisSize: .min,
      spacing: 5,
      children: [
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(color: dotColor, shape: .circle),
            ),
          ),
        ),
        Flexible(
          child: Text(
            '${words.cardType(type)}: $count',
            key: ValueKey('corsair_decks_stat_type_${type.name}'),
            style: texts.small.copyWith(
              color: count > 0 ? colors.ink : colors.inkSoft,
            ),
          ),
        ),
      ],
    );
  }
}

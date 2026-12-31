import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Overall Energy curve shape classification for a deck.
enum CostCurveProfile {
  /// No counted cards in the cost histogram.
  empty,

  /// Early-heavy curve (`0–2` costs represent at least 50% of cards, without a
  /// heavy late-end share).
  low,

  /// Evenly distributed curve across early, mid, and late costs.
  balanced,

  /// Top-heavy curve (`5+` costs represent at least 35% of cards).
  high,
}

/// Tempo band grouping Energy cost buckets (`0–2`, `3–4`, and `5+`).
enum CostCurveBand {
  /// Low-cost early plays (`0–2` Energy).
  early,

  /// Mid-cost curve plays (`3–4` Energy).
  mid,

  /// High-cost finishers (`5+` Energy).
  late,
}

/// Returns the [CostCurveBand] containing [bucket].
CostCurveBand costCurveBandForBucket(int bucket) {
  if (bucket <= 2) return .early;
  if (bucket <= 4) return .mid;
  return .late;
}

/// Normalized cost histogram metrics derived from raw bucket counts.
@immutable
class DeckCostCurveSummary {
  /// Creates an immutable [DeckCostCurveSummary].
  DeckCostCurveSummary({
    required List<int> buckets,
    required this.totalCards,
    required this.peakCount,
    required List<int> peakBuckets,
    required this.earlyCount,
    required this.midCount,
    required this.lateCount,
  }) : buckets = List.unmodifiable(buckets),
       peakBuckets = List.unmodifiable(peakBuckets);

  /// Card counts indexed by cost bucket `0`..`7` (where `7` represents `7+`).
  final List<int> buckets;

  /// Total positive card count across all normalized buckets.
  final int totalCards;

  /// Highest single-bucket count (`0` when [isEmpty]).
  final int peakCount;

  /// Sorted bucket indices (`0`..`7`) tied for [peakCount]; empty when
  /// [isEmpty].
  final List<int> peakBuckets;

  /// Card count across early-game buckets (`0–2`).
  final int earlyCount;

  /// Card count across mid-game buckets (`3–4`).
  final int midCount;

  /// Card count across late-game buckets (`5+`).
  final int lateCount;

  /// Whether no positive card counts are present.
  bool get isEmpty => totalCards == 0;

  /// Fraction of [totalCards] in the early (`0–2`) band.
  double get earlyShare => totalCards == 0 ? 0 : earlyCount / totalCards;

  /// Fraction of [totalCards] in the mid (`3–4`) band.
  double get midShare => totalCards == 0 ? 0 : midCount / totalCards;

  /// Fraction of [totalCards] in the late (`5+`) band.
  double get lateShare => totalCards == 0 ? 0 : lateCount / totalCards;

  /// Classified curve shape, giving top-heavy curves precedence.
  CostCurveProfile get profile {
    if (totalCards == 0) return .empty;
    if (lateShare >= 0.35) return .high;
    if (earlyShare >= 0.50) return .low;
    return .balanced;
  }

  /// Human-readable summary of peak cost bucket(s) and count.
  String get peakLabel {
    if (peakBuckets.isEmpty) return '';
    final labels = peakBuckets.map((bucket) => bucket == 7 ? '7+' : '$bucket');
    return 'Peak ${labels.join('/')} ($peakCount)';
  }
}

/// Normalizes [costCounts] into buckets `0`..`7` and computes summary metrics.
///
/// Negative values are ignored, negative bucket keys fold into `0`, and keys
/// `7` or higher fold into `7` (`7+`).
DeckCostCurveSummary computeCostCurveSummary(Map<int, int> costCounts) {
  final counts = List<int>.filled(8, 0);
  for (final entry in costCounts.entries) {
    if (entry.value <= 0) continue;
    final bucket = entry.key >= 7 ? 7 : (entry.key < 0 ? 0 : entry.key);
    counts[bucket] += entry.value;
  }

  var totalCards = 0;
  var peakCount = 0;
  for (final count in counts) {
    totalCards += count;
    if (count > peakCount) peakCount = count;
  }

  final peakBuckets = <int>[
    if (peakCount > 0)
      for (var bucket = 0; bucket < counts.length; bucket++)
        if (counts[bucket] == peakCount) bucket,
  ];

  return DeckCostCurveSummary(
    buckets: counts,
    totalCards: totalCards,
    peakCount: peakCount,
    peakBuckets: peakBuckets,
    earlyCount: counts[0] + counts[1] + counts[2],
    midCount: counts[3] + counts[4],
    lateCount: counts[5] + counts[6] + counts[7],
  );
}

/// Compact vertical bar chart visualizing the Energy cost distribution, curve
/// profile, peak bucket(s), and tempo mix of a deck (`0` through `6`, plus
/// `7+`).
class DeckCostCurveChart extends StatelessWidget {
  /// Creates a cost curve chart from [costCounts] (buckets `0`..`7`).
  const DeckCostCurveChart({
    required this.costCounts,
    required this.totalCards,
    this.words = const GameWords(),
    this.showsDetails = true,
    this.size,
    this.counterCounts,
    this.action,
    super.key,
  });

  /// What the game calls its parts.
  final GameWords words;

  /// Whether the total, the peak, and the tempo mix are there, too.
  final bool showsDetails;

  /// How full the deck is, beside the title.
  final Widget? size;

  /// How many cards have each counter, shown under the bars if it is there.
  final Map<int, int>? counterCounts;

  /// Beside the title, such as a button for more.
  final Widget? action;

  /// Map of cost bucket (`0`..`7`, where `7` represents `7+`) to card count.
  final Map<int, int> costCounts;

  /// Total cards represented across all buckets.
  final int totalCards;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final summary = computeCostCurveSummary(costCounts);
    final clampedTotal = totalCards < 0 ? 0 : totalCards;
    final headerTotal = clampedTotal > 0 ? clampedTotal : summary.totalCards;
    final unit = headerTotal == 1 ? 'card' : 'cards';
    final peak = math.max(1, summary.peakCount);

    final summaryParts = [
      for (var cost = 0; cost <= 7; cost++)
        if (summary.buckets[cost] > 0)
          'cost ${cost == 7 ? '7+' : '$cost'}: ${summary.buckets[cost]}',
    ];
    final chartSemanticsLabel =
        'Cost curve for $headerTotal $unit: ${summaryParts.join(', ')}. '
        '${summary.peakLabel}. '
        'Early 0–2: ${summary.earlyCount} '
        '(${(summary.earlyShare * 100).round()}%), '
        'Mid 3–4: ${summary.midCount} (${(summary.midShare * 100).round()}%), '
        'Late 5+: ${summary.lateCount} (${(summary.lateShare * 100).round()}%).';

    return DecoratedBox(
      decoration: RealmStyle.of(context)
          .plate(.card, color: colors.surface, line: colors.line),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 4,
          children: [
            Wrap(
              alignment: .spaceBetween,
              crossAxisAlignment: .center,
              children: [
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: .center,
                  children: [
                    Text('Cost Curve', style: texts.name),
                    ?size,
                  ],
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: .center,
                  children: [
                    if (!summary.isEmpty)
                      RealmTag(
                        key: const ValueKey('corsair_decks_cost_curve_profile'),
                        tone: _profileTone(summary.profile),
                        child: Text(_profileLabel(summary.profile)),
                      ),
                    if (showsDetails)
                      Text(
                        '$headerTotal $unit',
                        key: const ValueKey('corsair_decks_cost_curve_total'),
                        style: texts.small.copyWith(color: colors.inkSoft),
                      ),
                    ?action,
                  ],
                ),
              ],
            ),
            if (summary.isEmpty)
              Semantics(
                label: 'Cost curve empty',
                child: Text(
                  'Add cards to see your ${words.energy} cost curve and tempo mix.',
                  key: const ValueKey('corsair_decks_cost_curve_empty'),
                  style: texts.small.copyWith(color: colors.inkSoft),
                ),
              )
            else ...[
              Semantics(
                container: true,
                label: chartSemanticsLabel,
                child: ExcludeSemantics(
                  child: SizedBox(
                    // The numbers grow with the text, the bars do not.
                    height: 26 + MediaQuery.textScalerOf(context).scale(36),
                    child: Row(
                      crossAxisAlignment: .end,
                      children: [
                        for (var cost = 0; cost <= 7; cost++)
                          Expanded(
                            child: HighlightSource(
                              highlight: CostHighlight(cost),
                              // No gap between them, or all cards would flash
                              // while the mouse goes from one to the next.
                              child: Padding(
                                padding: const .symmetric(horizontal: 3),
                                child: _CostBar(
                                  bucket: cost,
                                  label: cost == 7 ? '7+' : '$cost',
                                  count: summary.buckets[cost],
                                  peak: peak,
                                  isPeak: summary.peakBuckets.contains(cost),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (showsDetails) ...[
                _TempoMixBar(
                  key: const ValueKey('corsair_decks_cost_curve_tempo_bar'),
                  earlyCount: summary.earlyCount,
                  midCount: summary.midCount,
                  lateCount: summary.lateCount,
                  colors: colors,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: .center,
                  children: [
                    _TempoLegendItem(
                      textKey: const ValueKey('corsair_decks_cost_tempo_early'),
                      label: 'Early ${(summary.earlyShare * 100).round()}%',
                      count: summary.earlyCount,
                      dotColor: colors.leaf,
                    ),
                    _TempoLegendItem(
                      textKey: const ValueKey('corsair_decks_cost_tempo_mid'),
                      label: 'Mid ${(summary.midShare * 100).round()}%',
                      count: summary.midCount,
                      dotColor: colors.brand,
                    ),
                    _TempoLegendItem(
                      textKey: const ValueKey('corsair_decks_cost_tempo_late'),
                      label: 'Late ${(summary.lateShare * 100).round()}%',
                      count: summary.lateCount,
                      dotColor: colors.ember,
                    ),
                    Text(
                      summary.peakLabel,
                      key: const ValueKey('corsair_decks_cost_curve_peak'),
                      style: texts.tiny.copyWith(
                        color: colors.inkSoft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ],
            if (counterCounts case final counts?)
              Padding(
                padding: const .only(top: 4),
                child: _Counters(cards: counts, word: words.counter),
              ),
          ],
        ),
      ),
    );
  }
}

/// How many cards a deck has with each counter, also with none.
class const _Counters({
  required final Map<int, int> cards,

  /// What the game calls it.
  required final String word,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    // The usual ones, also if the deck has none of them yet.
    final counts = {0: 0, 1000: 0, 2000: 0, ...cards};
    return Row(
      spacing: 6,
      children: [
        for (final counter in counts.keys.toList()..sort())
          Expanded(
            child: HighlightSource(
              highlight: CounterHighlight(counter),
              child: Semantics(
                container: true,
                label:
                    '${counts[counter]} '
                    '${counts[counter] == 1 ? 'card' : 'cards'} with '
                    '${counter == 0 ? 'no $word' : '$word +$counter'}',
                excludeSemantics: true,
                child: Container(
                  key: ValueKey('corsair_decks_counter_$counter'),
                  padding: const .all(4),
                  decoration: BoxDecoration(
                    color: colors.sunken,
                    borderRadius: .circular(4),
                  ),
                  child: Column(
                    children: [
                      Text('${counts[counter]}', style: texts.label),
                      Text(
                        counter == 0 ? 'No $word' : '$word +$counter',
                        textAlign: .center,
                        style: texts.tiny,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

RealmTone _profileTone(CostCurveProfile profile) => switch (profile) {
  .empty => .calm,
  .low => .good,
  .balanced => .brand,
  .high => .attention,
};

String _profileLabel(CostCurveProfile profile) => switch (profile) {
  .empty => 'Empty',
  .low => 'Low Curve',
  .balanced => 'Balanced',
  .high => 'High Curve',
};

({Color bar, Color soft, Color onSoft}) _bandColors(
  CostCurveBand band,
  RealmColors colors,
) => switch (band) {
  .early => (
    bar: colors.leaf,
    soft: colors.leafSoft,
    onSoft: colors.onLeafSoft,
  ),
  .mid => (
    bar: colors.brand,
    soft: colors.brandSoft,
    onSoft: colors.onBrandSoft,
  ),
  .late => (
    bar: colors.ember,
    soft: colors.emberSoft,
    onSoft: colors.onEmberSoft,
  ),
};

class _CostBar extends StatelessWidget {
  const _CostBar({
    required this.bucket,
    required this.label,
    required this.count,
    required this.peak,
    required this.isPeak,
  });

  final int bucket;
  final String label;
  final int count;
  final int peak;
  final bool isPeak;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final bandColors = _bandColors(costCurveBandForBucket(bucket), colors);
    final fraction = count == 0 ? 0.0 : (count / peak).clamp(0.12, 1.0);
    final barColor = count == 0
        ? colors.line
        : isPeak
        ? bandColors.bar
        : bandColors.bar.withValues(alpha: 0.72);

    final axisText = Text(
      label,
      key: ValueKey('corsair_decks_cost_label_$bucket'),
      maxLines: 1,
      style: texts.tiny.copyWith(
        color: isPeak ? bandColors.onSoft : colors.inkSoft,
        fontWeight: isPeak ? FontWeight.w700 : null,
      ),
    );

    return Column(
      mainAxisAlignment: .end,
      spacing: 1,
      children: [
        FittedBox(
          fit: .scaleDown,
          child: Text(
            '$count',
            key: ValueKey('corsair_decks_cost_count_$bucket'),
            maxLines: 1,
            style: texts.tiny.copyWith(
              color: count > 0 ? colors.ink : colors.inkSoft,
              fontWeight: isPeak ? FontWeight.w700 : null,
            ),
          ),
        ),
        Expanded(
          child: FractionallySizedBox(
            widthFactor: 0.78,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.sunken,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Align(
                alignment: .bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: fraction == 0 ? 0.06 : fraction,
                  widthFactor: 1,
                  child: DecoratedBox(
                    key: ValueKey('corsair_decks_cost_bar_$bucket'),
                    decoration: BoxDecoration(
                      color: barColor,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        FittedBox(
          fit: .scaleDown,
          child: isPeak
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: bandColors.soft,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: axisText,
                  ),
                )
              : axisText,
        ),
      ],
    );
  }
}

class _TempoMixBar extends StatelessWidget {
  const _TempoMixBar({
    required this.earlyCount,
    required this.midCount,
    required this.lateCount,
    required this.colors,
    super.key,
  });

  final int earlyCount;
  final int midCount;
  final int lateCount;
  final RealmColors colors;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: 5,
          child: Row(
            crossAxisAlignment: .stretch,
            children: [
              if (earlyCount > 0)
                Expanded(
                  flex: earlyCount,
                  child: ColoredBox(color: colors.leaf),
                ),
              if (midCount > 0)
                Expanded(
                  flex: midCount,
                  child: ColoredBox(color: colors.brand),
                ),
              if (lateCount > 0)
                Expanded(
                  flex: lateCount,
                  child: ColoredBox(color: colors.ember),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TempoLegendItem extends StatelessWidget {
  const _TempoLegendItem({
    required this.textKey,
    required this.label,
    required this.count,
    required this.dotColor,
  });

  final Key textKey;
  final String label;
  final int count;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Row(
      mainAxisSize: .min,
      spacing: 4,
      children: [
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(color: dotColor, shape: .circle),
            ),
          ),
        ),
        Text(
          label,
          key: textKey,
          style: texts.tiny.copyWith(
            color: count > 0 ? colors.ink : colors.inkSoft,
          ),
        ),
      ],
    );
  }
}

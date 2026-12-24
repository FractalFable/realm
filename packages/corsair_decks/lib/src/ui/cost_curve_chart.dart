import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Compact vertical bar chart visualizing the Energy cost distribution of a
/// deck (`0` through `6`, plus `7+`).
class DeckCostCurveChart extends StatelessWidget {
  /// Creates a cost curve chart from [costCounts] (buckets `0`..`7`).
  const DeckCostCurveChart({
    required this.costCounts,
    required this.totalCards,
    super.key,
  });

  /// Map of cost bucket (`0`..`7`, where `7` represents `7+`) to card count.
  final Map<int, int> costCounts;

  /// Total cards represented across all buckets.
  final int totalCards;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    var peak = 1;
    for (var cost = 0; cost <= 7; cost++) {
      peak = math.max(peak, costCounts[cost] ?? 0);
    }

    final summaryParts = [
      for (var cost = 0; cost <= 7; cost++)
        if ((costCounts[cost] ?? 0) > 0)
          'cost ${cost == 7 ? '7+' : '$cost'}: ${costCounts[cost]}',
    ];
    final semanticsLabel = summaryParts.isEmpty
        ? 'Cost curve empty'
        : 'Cost curve for $totalCards cards: ${summaryParts.join(', ')}';

    return Semantics(
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: DecoratedBox(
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
                    Text('Cost Curve', style: textTheme.titleSmall),
                    Text(
                      '$totalCards cards',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  height: 76,
                  child: Row(
                    crossAxisAlignment: .end,
                    spacing: 6,
                    children: [
                      for (var cost = 0; cost <= 7; cost++)
                        Expanded(
                          child: _CostBar(
                            label: cost == 7 ? '7+' : '$cost',
                            count: costCounts[cost] ?? 0,
                            peak: peak,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CostBar extends StatelessWidget {
  const _CostBar({
    required this.label,
    required this.count,
    required this.peak,
  });

  final String label;
  final int count;
  final int peak;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final fraction = count == 0 ? 0.0 : (count / peak).clamp(0.12, 1.0);
    return Column(
      mainAxisAlignment: .end,
      spacing: 2,
      children: [
        Text(
          '$count',
          style: textTheme.labelSmall?.copyWith(
            color: count > 0
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          ),
        ),
        Expanded(
          child: Align(
            alignment: .bottomCenter,
            child: FractionallySizedBox(
              heightFactor: fraction == 0 ? 0.06 : fraction,
              widthFactor: 0.72,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: count > 0
                      ? colorScheme.primary
                      : colorScheme.outlineVariant,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

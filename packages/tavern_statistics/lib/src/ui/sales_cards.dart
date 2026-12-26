import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import 'statistics_strings.dart';

/// One number: what it is called in tests, what it is, how much, and more about
/// it, if there is more.
typedef SalesFigure = (String id, String label, String value, String? details);

/// The most important numbers, four in all.
class SalesFigures extends StatelessWidget {
  /// Shows [figures].
  const SalesFigures(this.figures, {super.key});

  /// From left to right.
  final List<SalesFigure> figures;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final inRow = constraints.maxWidth >= 720 ? 4 : 2;
        final tiles = [
          for (final (id, label, value, details) in figures)
            Expanded(
              child: Card.filled(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(label, style: theme.textTheme.bodyMedium),
                        // Smaller rather than cut off.
                        FittedBox(
                          fit: .scaleDown,
                          child: Text(
                            value,
                            key: ValueKey('tavern_statistics_$id'),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: .w600,
                            ),
                          ),
                        ),
                        if (details != null)
                          Text(details, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ];
        return Column(
          spacing: 12,
          children: [
            for (var i = 0; i < tiles.length; i += inRow)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: .stretch,
                  spacing: 12,
                  children: tiles.sublist(i, i + inRow),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Something that sold well.
typedef BestSeller = ({String id, String name, num quantity, int amount});

/// What brought in the most.
class BestSellers extends StatelessWidget {
  /// Shows [items], of which there is at least one.
  const BestSellers({
    required this.currencyCode,
    required this.items,
    super.key,
  });

  /// The currency of all amounts.
  final String currencyCode;

  /// Best first.
  final List<BestSeller> items;

  @override
  Widget build(BuildContext context) {
    final strings = StatisticsStrings.of(context);
    final theme = Theme.of(context);
    final most = items.first.amount;
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                strings.bestSellers,
                style: theme.textTheme.titleMedium,
              ),
            ),
            for (final item in items)
              MergeSemantics(
                key: ValueKey('item ${item.id}'),
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    spacing: 4,
                    children: [
                      // The price goes below a name that needs the room.
                      Wrap(
                        alignment: .spaceBetween,
                        spacing: 12,
                        children: [
                          Text(
                            '${strings.number(item.quantity)} × '
                            '${item.name}',
                          ),
                          Text(
                            strings.price(
                              Money(
                                minorUnits: item.amount,
                                currencyCode: currencyCode,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (item.amount > 0)
                        FractionallySizedBox(
                          alignment: .centerLeft,
                          widthFactor: item.amount / most,
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              borderRadius: const BorderRadius.horizontal(
                                right: .circular(4),
                              ),
                            ),
                          ),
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

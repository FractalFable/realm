import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/sales_period.dart';
import 'sales_chart.dart';
import 'statistics_strings.dart';

/// The figures, charts and best sellers of [period], in one currency at a time.
class SalesView extends StatefulWidget {
  /// Creates the view.
  const SalesView({required this.period, required this.statistics, super.key});

  /// The days that [statistics] are about.
  final SalesPeriod period;

  /// What was sold and paid.
  final SalesStatisticsDto statistics;

  @override
  State<SalesView> createState() => _SalesViewState();
}

class _SalesViewState extends State<SalesView> {
  String? _currency;

  @override
  Widget build(BuildContext context) {
    final strings = StatisticsStrings.of(context);
    final theme = Theme.of(context);
    final currencies = widget.statistics.currencies;
    if (currencies.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(48),
        child: Text(strings.empty, textAlign: .center),
      );
    }
    final sales = currencies.firstWhere(
      (sales) => sales.currencyCode == _currency,
      orElse: () => currencies.first,
    );
    final period = widget.period;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        if (currencies.length > 1)
          Align(
            alignment: .centerLeft,
            child: SegmentedButton<String>(
              segments: [
                for (final CurrencySalesDto(:currencyCode) in currencies)
                  ButtonSegment(value: currencyCode, label: Text(currencyCode)),
              ],
              selected: {sales.currencyCode},
              onSelectionChanged: (chosen) =>
                  setState(() => _currency = chosen.single),
            ),
          ),
        _figures(theme, strings, sales),
        // Guests can pay for an order from before.
        if (!sales.days.any((day) => day.orders > 0))
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(strings.empty, textAlign: .center),
          )
        else ...[
          if (period.length != .day)
            SalesChart(
              id: 'days',
              title: strings.byDay,
              currencyCode: sales.currencyCode,
              columns: [
                for (final (i, day) in period.days.indexed)
                  (
                    name: strings.dayName(day),
                    tick: switch (period.length) {
                      .month => i % 5 == 0 ? '${day.day}' : null,
                      _ => strings.weekdays[i].substring(0, 3),
                    },
                    sales: sales.days[i],
                  ),
              ],
            ),
          SalesChart(
            id: 'hours',
            title: strings.byHour,
            currencyCode: sales.currencyCode,
            columns: [
              for (final (i, sales) in sales.hours.indexed)
                (
                  name: strings.hourName((SalesPeriod.startHour + i) % 24),
                  tick: i % 4 == 0
                      ? '${(SalesPeriod.startHour + i) % 24}:00'
                      : null,
                  sales: sales,
                ),
            ],
          ),
        ],
        if (sales.items.isNotEmpty) _items(theme, strings, sales),
        Text(
          strings.explanation,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _figures(
    ThemeData theme,
    StatisticsStrings strings,
    CurrencySalesDto sales,
  ) {
    String price(int amount) => strings.price(
      Money(minorUnits: amount, currencyCode: sales.currencyCode),
    );
    final total = sales.days.fold(SalesDto.none, (sum, day) => sum + day);
    List<String> byMethod(Map<PaymentMethod, int> amounts) => [
      for (final method in PaymentMethod.values)
        if (amounts[method] case final amount?)
          '${strings.methods[method.name] ?? method.name} ${price(amount)}',
    ];
    final methods = [
      ...byMethod(sales.payments),
      for (final refund in byMethod(sales.refunds))
        '${strings.givenBack} $refund',
    ];
    final figures = [
      ('sales', strings.sales, price(total.amount), null),
      (
        'paid',
        strings.paid,
        price(sales.payments.values.fold(0, (sum, amount) => sum + amount)),
        methods.isEmpty ? null : methods.join('\n'),
      ),
      ('orders', strings.orders, strings.number(total.orders), null),
      (
        'average',
        strings.averageOrder,
        total.orders == 0 ? '–' : price((total.amount / total.orders).round()),
        null,
      ),
    ];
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

  Widget _items(
    ThemeData theme,
    StatisticsStrings strings,
    CurrencySalesDto sales,
  ) {
    final most = sales.items.first.amount;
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
            for (final item in sales.items)
              MergeSemantics(
                key: ValueKey('item ${item.itemId}'),
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    spacing: 4,
                    children: [
                      Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: Text(
                              '${strings.number(item.quantity)} × '
                              '${item.name.resolve(strings.name)}',
                            ),
                          ),
                          Text(
                            strings.price(
                              Money(
                                minorUnits: item.amount,
                                currencyCode: sales.currencyCode,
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

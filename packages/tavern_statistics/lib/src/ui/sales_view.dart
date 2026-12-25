import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/sales_period.dart';
import 'sales_cards.dart';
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
        _figures(strings, sales),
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
        if (sales.items.isNotEmpty)
          BestSellers(
            currencyCode: sales.currencyCode,
            items: [
              for (final item in sales.items)
                (
                  id: item.itemId,
                  name: item.name.resolve(strings.name),
                  quantity: item.quantity,
                  amount: item.amount,
                ),
            ],
          ),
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

  Widget _figures(StatisticsStrings strings, CurrencySalesDto sales) {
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
    return SalesFigures(figures);
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/sales_period.dart';
import 'sales_cards.dart';
import 'sales_chart.dart';
import 'statistics_strings.dart';
import 'till_strings.dart';

/// What the venue's till sold in [period], and whether Tavern has all of it.
class TillSalesView extends StatelessWidget {
  /// Creates the view.
  const TillSalesView({
    required this.period,
    required this.till,
    required this.today,
    super.key,
  });

  /// The days that [till] is about.
  final SalesPeriod period;

  /// What was sold, or `null` if that could not be fetched.
  final TillStatisticsDto? till;

  /// The date at the venue, as midnight UTC.
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final strings = TillStrings.of(context);
    final till = this.till;
    if (till == null) {
      return _message(strings.failed);
    }
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        _TillStatus(till, period: period, today: today),
        if (till.currencies.isEmpty) _message(strings.empty),
        // A till has one currency, unless the venue has changed it.
        for (final sales in till.currencies) ..._sales(context, sales),
        Text(
          strings.explanation,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  static Widget _message(String text) => Padding(
    padding: const EdgeInsets.all(48),
    child: Text(text, textAlign: .center),
  );

  List<Widget> _sales(BuildContext context, TillSalesDto sales) {
    final texts = StatisticsStrings.of(context);
    final strings = TillStrings.of(context);
    final TillSalesDto(:currencyCode, :inTavern) = sales;
    String price(int amount) =>
        texts.price(Money(minorUnits: amount, currencyCode: currencyCode));
    final total = sales.days.fold(SalesDto.none, (sum, day) => sum + day);
    final paid = sales.payments.fold(0, (sum, way) => sum + way.amount);
    // The charts of a second currency need other names.
    final suffix = sales == till!.currencies.first ? '' : '_$currencyCode';
    return [
      SalesFigures([
        (
          'till_sales$suffix',
          texts.sales,
          price(total.amount),
          '${strings.throughTavern} ${price(inTavern.amount)}\n'
              '${strings.onlyInTill} ${price(total.amount - inTavern.amount)}',
        ),
        (
          'till_paid$suffix',
          texts.paid,
          price(paid),
          sales.payments.isEmpty
              ? null
              : [
                  for (final way in sales.payments)
                    '${way.name} ${price(way.amount)}',
                ].join('\n'),
        ),
        (
          'till_receipts$suffix',
          strings.receipts,
          texts.number(total.orders),
          null,
        ),
        (
          'till_average$suffix',
          strings.averageReceipt,
          total.orders == 0
              ? '–'
              : price((total.amount / total.orders).round()),
          null,
        ),
      ]),
      if (period.length != .day)
        SalesChart(
          id: 'till_days$suffix',
          title: texts.byDay,
          currencyCode: currencyCode,
          countsReceipts: true,
          columns: [
            for (final (i, day) in period.days.indexed)
              (
                name: texts.dayName(day),
                tick: switch (period.length) {
                  .month => i % 5 == 0 ? '${day.day}' : null,
                  _ => texts.weekdays[i].substring(0, 3),
                },
                sales: sales.days[i],
              ),
          ],
        ),
      if (sales.hours.any((hour) => hour != .none))
        SalesChart(
          id: 'till_hours$suffix',
          title: texts.byHour,
          currencyCode: currencyCode,
          countsReceipts: true,
          columns: [
            for (final (hour, sales) in sales.hours.indexed)
              (
                name: texts.hourName(hour),
                tick: hour % 4 == 0 ? '$hour:00' : null,
                sales: sales,
              ),
          ],
        ),
      if (sales.articles.isNotEmpty)
        BestSellers(
          currencyCode: currencyCode,
          items: [
            for (final article in sales.articles)
              (
                id: article.articleId,
                name: article.name,
                quantity: article.thousandths / 1000,
                amount: article.amount,
              ),
          ],
        ),
    ];
  }
}

/// Whether the server gets everything from the till.
class _TillStatus extends StatelessWidget {
  const _TillStatus(this.till, {required this.period, required this.today});

  final TillStatisticsDto till;
  final SalesPeriod period;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final texts = StatisticsStrings.of(context);
    final strings = TillStrings.of(context);
    final theme = Theme.of(context);
    final TillStatisticsDto(
      :isConnected,
      :problem,
      :unreadDays,
      :incompleteDays,
      :readAt,
    ) = till;
    // What was too old when the till was new never comes, and is no problem.
    final oldest = today.subtract(const Duration(days: tillDaysBack));
    final missing = [
      for (final day in unreadDays)
        if (!day.isBefore(oldest)) day,
    ];
    final tooOld = [
      for (final day in unreadDays)
        if (day.isBefore(oldest)) day,
    ];
    final hasTrouble = !isConnected || problem != null || missing.isNotEmpty;
    // Says nothing about days that are not over, or not shown.
    final isUpToDate =
        !hasTrouble &&
        readAt != null &&
        unreadDays.isEmpty &&
        period.firstDay.isBefore(today);
    final lines = [
      if (!isConnected) strings.notConnected,
      if (problem != null) strings.problems[problem]!,
      if (missing.isNotEmpty)
        '${strings.notRead} ${strings.days(texts, missing)}',
      if (isUpToDate) strings.upToDate,
      if (tooOld.isNotEmpty) '${strings.tooOld} ${strings.days(texts, tooOld)}',
      if (incompleteDays.isNotEmpty)
        '${strings.incomplete} ${strings.days(texts, incompleteDays)}',
      if (readAt != null)
        '${strings.lastRead} ${strings.time(texts, readAt)}'
      else if (isConnected)
        strings.neverRead,
    ];
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: .start,
          spacing: 12,
          children: [
            Icon(
              hasTrouble
                  ? Icons.sync_problem
                  : isUpToDate
                  ? Icons.check_circle_outline
                  : Icons.info_outline,
              color: hasTrouble
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
            ),
            Expanded(
              child: Text(
                lines.join('\n'),
                key: const ValueKey('tavern_statistics_till_status'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

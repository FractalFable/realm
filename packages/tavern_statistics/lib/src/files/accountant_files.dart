import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/sales_export_cubit.dart';
import '../cubit/sales_period.dart';
import '../ui/export_strings.dart';

/// Writes what the venue sold in [period] as spreadsheets in the language of
/// [strings]. A file that would only have a header is `null`.
class const AccountantFiles({
  required final ExportStrings strings,
  required final SalesPeriod period,

  /// The date of the day that is not over yet, as midnight UTC.
  required final DateTime today,
}) {
  /// The name of a file, such as `items-sold-2026-12-01-2026-12-31.csv`.
  String nameOf(ExportKind kind) {
    final first = _date(period.days.first);
    final last = _date(period.days.last);
    final days = first == last ? first : '$first-$last';
    return '${strings.kinds[kind]!.$3}-$days.csv';
  }

  /// One row for each day and currency.
  String? salesByDay(SalesExportDto export) => _file(
    [
      strings.date,
      strings.currency,
      strings.orders,
      strings.sales,
      for (final method in PaymentMethod.values) strings.paid[method]!,
      strings.paidTotal,
      for (final method in PaymentMethod.values) strings.back[method]!,
      strings.backTotal,
      strings.left,
    ],
    [
      for (final CurrencySalesExportDto(:currencyCode, :days)
          in export.currencies)
        for (final (i, date) in period.days.indexed)
          if (days[i] case final day when !date.isAfter(today) || day != _none)
            [
              _date(date),
              currencyCode,
              '${day.sales.orders}',
              ...[
                day.sales.amount,
                for (final method in PaymentMethod.values)
                  day.payments[method] ?? 0,
                _sum(day.payments),
                for (final method in PaymentMethod.values)
                  day.refunds[method] ?? 0,
                _sum(day.refunds),
                _sum(day.payments) - _sum(day.refunds),
              ].map((amount) => _amount(amount, currencyCode)),
            ],
    ],
  );

  /// One row for each item and currency, the best first.
  String? itemsSold(SalesExportDto export) => _file(
    [strings.item, strings.quantity, strings.sales, strings.currency],
    [
      for (final CurrencySalesExportDto(:currencyCode, :items)
          in export.currencies)
        for (final item in items)
          [
            _text(item.name.resolve(strings.name)),
            '${item.quantity}',
            _amount(item.amount, currencyCode),
            currencyCode,
          ],
    ],
  );

  /// One row for each report, the oldest first.
  String? cashReports(CashReportsDto export) => _file(
    [
      strings.report,
      strings.countedAt,
      strings.countedBy,
      strings.covers,
      strings.firstPayment,
      strings.lastPayment,
      strings.payments,
      strings.currency,
      strings.openingFloat,
      strings.cashTaken,
      strings.cashBack,
      strings.expected,
      strings.counted,
      strings.difference,
      strings.cardTaken,
      strings.cardBack,
      strings.note,
    ],
    [
      for (final report in export.reports.reversed)
        [
          '${report.id}',
          _time(report.createdAt),
          _text(report.displayName ?? strings.noName),
          strings.scopes[report.scope]!,
          _time(report.takings.firstAt),
          _time(report.takings.lastAt),
          '${report.takings.payments}',
          report.takings.currencyCode,
          ...[
            report.openingFloat,
            report.takings.cash,
            report.takings.cashBack,
            report.expected,
            report.counted,
            report.difference,
            report.takings.card,
            report.takings.cardBack,
          ].map(_money),
          _text(report.note ?? ''),
        ],
    ],
  );

  static final _none = DaySalesDto(
    sales: .none,
    payments: const {},
    refunds: const {},
  );

  String? _file(List<String> header, List<List<String>> rows) => rows.isEmpty
      ? null
      // Without the mark in front, Excel takes č for something else.
      : '\ufeff${formatCsv([header, ...rows], separator: strings.hasDecimalComma ? ';' : ',')}';

  static int _sum(Map<PaymentMethod, int> amounts) =>
      amounts.values.fold(0, (sum, amount) => sum + amount);

  String _amount(int minorUnits, String currencyCode) =>
      _money(Money(minorUnits: minorUnits, currencyCode: currencyCode));

  String _money(Money money) => strings.hasDecimalComma
      ? money.decimalText.replaceAll('.', ',')
      : money.decimalText;

  static String _date(DateTime day) => day.toIso8601String().substring(0, 10);

  /// A moment on this device's clock, such as `2026-12-24 16:05`.
  static String _time(DateTime moment) =>
      moment.toLocal().toIso8601String().substring(0, 16).replaceAll('T', ' ');

  /// What a person typed. A spreadsheet would run it as a formula if it starts
  /// like one, so it gets a mark in front that says that it is text.
  static String _text(String typed) =>
      typed.startsWith(_formula) ? "'$typed" : typed;

  static final _formula = RegExp(r'\s*[=+\-@]');
}

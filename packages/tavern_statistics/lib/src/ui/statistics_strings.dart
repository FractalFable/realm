import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/sales_period.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum StatisticsStrings {
  en(
    title: 'Statistics',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    previous: 'Earlier',
    next: 'Later',
    now: 'Today',
    lengths: {.day: 'Day', .week: 'Week', .month: 'Month'},
    sales: 'Sales',
    orders: 'Orders',
    averageOrder: 'Average order',
    paid: 'Paid',
    givenBack: 'Given back:',
    methods: {'cash': 'Cash', 'card': 'Card', 'online': 'Online'},
    byDay: 'Sales by day',
    byHour: 'Sales by hour',
    bestSellers: 'Best sellers',
    best: 'Best',
    asTable: 'Show as a table',
    asChart: 'Show as a chart',
    empty: 'Nothing was sold in this time.',
    explanation:
        'Sales are all orders that were not cancelled, also those that are '
        'not paid yet. Money that guests got back is listed under what was '
        'paid, and not taken off. A day starts and ends at 5:00.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
    weekdays: [
      ...['Monday', 'Tuesday', 'Wednesday', 'Thursday'],
      ...['Friday', 'Saturday', 'Sunday'],
    ],
    months: [
      ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
      ...['August', 'September', 'October', 'November', 'December'],
    ],
  ),
  sl(
    title: 'Statistika',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    previous: 'Prej',
    next: 'Pozneje',
    now: 'Danes',
    lengths: {.day: 'Dan', .week: 'Teden', .month: 'Mesec'},
    sales: 'Prodaja',
    orders: 'Naročila',
    averageOrder: 'Povprečno naročilo',
    paid: 'Plačano',
    givenBack: 'Vrnjeno:',
    methods: {'cash': 'Gotovina', 'card': 'Kartica', 'online': 'Splet'},
    byDay: 'Prodaja po dnevih',
    byHour: 'Prodaja po urah',
    bestSellers: 'Najbolj prodajano',
    best: 'Najboljše',
    asTable: 'Pokaži kot tabelo',
    asChart: 'Pokaži kot graf',
    empty: 'V tem času ni bilo nič prodano.',
    explanation:
        'Prodaja so vsa naročila, ki niso bila preklicana, tudi še neplačana. '
        'Denar, ki so ga gostje dobili nazaj, je naveden pod plačanim in ni '
        'odštet. Dan se začne in konča ob 5.00.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    weekdays: [
      ...['Ponedeljek', 'Torek', 'Sreda', 'Četrtek'],
      ...['Petek', 'Sobota', 'Nedelja'],
    ],
    months: [
      ...['Januar', 'Februar', 'Marec', 'April', 'Maj', 'Junij', 'Julij'],
      ...['Avgust', 'September', 'Oktober', 'November', 'December'],
    ],
  );

  const StatisticsStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.previous,
    required this.next,
    required this.now,
    required this.lengths,
    required this.sales,
    required this.orders,
    required this.averageOrder,
    required this.paid,
    required this.givenBack,
    required this.methods,
    required this.byDay,
    required this.byHour,
    required this.bestSellers,
    required this.best,
    required this.asTable,
    required this.asChart,
    required this.empty,
    required this.explanation,
    required this.unreachable,
    required this.failed,
    required this.weekdays,
    required this.months,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String previous;
  final String next;
  final String now;
  final Map<PeriodLength, String> lengths;
  final String sales;
  final String orders;
  final String averageOrder;
  final String paid;

  /// Stands before how it was given back, and how much.
  final String givenBack;

  /// By the name of the [PaymentMethod].
  final Map<String, String> methods;
  final String byDay;
  final String byHour;
  final String bestSellers;
  final String best;
  final String asTable;
  final String asChart;
  final String empty;
  final String explanation;
  final String unreachable;
  final String failed;

  /// From Monday.
  final List<String> weekdays;

  /// From January.
  final List<String> months;

  /// The texts in the language of the device, or in English.
  static StatisticsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a day, such as `Monday, Dec 28`.
  String dayName(DateTime day) => '${weekdays[day.weekday - 1]}, ${date(day)}';

  /// Names [period], such as `Dec 28 – Jan 3, 2027`.
  String periodName(SalesPeriod period) {
    final SalesPeriod(:firstDay, :end) = period;
    final last = end.subtract(const Duration(days: 1));
    final comma = this == en ? ',' : '';
    return switch (period.length) {
      .day => '${dayName(firstDay)}$comma ${firstDay.year}',
      .week => '${date(firstDay)} – ${date(last)}$comma ${last.year}',
      .month => '${months[firstDay.month - 1]} ${firstDay.year}',
    };
  }

  /// Names a date without its year, such as `Dec 28`.
  String date(DateTime day) => switch (this) {
    en => const DefaultMaterialLocalizations().formatShortMonthDay(day),
    sl => '${day.day}. ${day.month}.',
  };

  /// Names an hour, such as `18:00–19:00`.
  String hourName(int hour) => '$hour:00–${(hour + 1) % 24}:00';

  /// Counts orders, such as `12 orders`.
  String orderCount(int count) => switch (this) {
    en => count == 1 ? '1 order' : '${number(count)} orders',
    sl =>
      '${number(count)} ${switch (count % 100) {
        1 => 'naročilo',
        2 => 'naročili',
        3 || 4 => 'naročila',
        _ => 'naročil',
      }}',
  };

  /// Counts the till's receipts, such as `12 receipts`.
  String receiptCount(int count) => switch (this) {
    en => count == 1 ? '1 receipt' : '${number(count)} receipts',
    sl =>
      '${number(count)} ${switch (count % 100) {
        1 => 'račun',
        2 => 'računa',
        3 || 4 => 'računi',
        _ => 'računov',
      }}',
  };

  /// Writes [count] the way this language writes it.
  String number(num count) => NumberFormat.decimalPattern(name).format(count);

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));

  /// Formats [money] for an axis, such as `€200` or `€20K`.
  String shortPrice(Money money) {
    final amount = money.minorUnits / pow(10, money.decimalDigits);
    return amount >= 10000
        ? NumberFormat.compactSimpleCurrency(
            locale: name,
            name: money.currencyCode,
          ).format(amount)
        : NumberFormat.simpleCurrency(
            locale: name,
            name: money.currencyCode,
            decimalDigits: amount == amount.roundToDouble()
                ? 0
                : money.decimalDigits,
          ).format(amount);
  }

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}

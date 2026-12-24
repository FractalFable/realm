import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/bills_cubit.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum BillsStrings {
  en(
    title: 'Bills',
    loading: 'Loading the bills',
    retry: 'Try again',
    empty: 'No open bills. A table gets one with its first order.',
    offline:
        'No live connection. The bills are updated now and then, and can be a '
        'little behind.',
    outdated: 'We cannot reach the server. These bills may be out of date.',
    due: 'Left to pay',
    unclear: 'A payment is unclear',
    understood: 'Understood',
    total: 'Total',
    close: 'Close',
    notServed: 'Not served yet',
    someNotServed: 'Some orders are not served yet.',
    cash: 'Cash',
    card: 'Card',
    online: 'Online',
    cancel: 'Cancel',
    moveBill: 'Move to another table',
    moveOrder: 'Move this order',
    joins: 'Joins the open bill there',
    noOtherTable: 'There is no other table.',
    bothPaid: 'Both tables have part payments. One of them has to pay the rest first.',
    orderPaid: 'The guests have already paid for more than what would stay on this bill, so this order cannot move.',
    partAll: 'Everything',
    partAmount: 'Amount',
    partSplit: 'Split equally',
    partLines: 'Choose items',
    less: 'Fewer',
    more: 'More',
    toTake: 'To take',
    cannotUndo: 'You cannot undo this.',
    changed: 'The bill has changed. Look at it again.',
    gone: 'This bill is no longer open. It was paid or moved.',
    currency: 'That table has an open bill in another currency.',
    unreachable: 'We could not reach the server. Look at the bill again.',
    failed: 'Something went wrong. Try again.',
    payingOnline: 'A guest is paying online now',
    payingOnlineAdvice:
        'A guest is paying this bill online now. Wait a moment before you take '
        'money, or somebody pays twice.',
    givenBackUnclear:
        'We could not reach the server. If the entry is still on the list, try '
        'again.',
    givenBack: 'Given back',
    givenBackOnly:
        'Tavern only takes this off the list. It does not send any money.',
  ),
  sl(
    title: 'Računi',
    loading: 'Nalaganje računov',
    retry: 'Poskusi znova',
    empty: 'Ni odprtih računov. Miza ga dobi s prvim naročilom.',
    offline:
        'Ni žive povezave. Računi se osvežijo občasno in lahko malo zamujajo.',
    outdated: 'Strežnik ni dosegljiv. Ti računi so morda zastareli.',
    due: 'Še za plačilo',
    unclear: 'Eno plačilo ni jasno',
    understood: 'Razumem',
    total: 'Skupaj',
    close: 'Zapri',
    notServed: 'Še ni postreženo',
    someNotServed: 'Nekatera naročila še niso postrežena.',
    cash: 'Gotovina',
    card: 'Kartica',
    online: 'Na spletu',
    cancel: 'Prekliči',
    moveBill: 'Premakni k drugi mizi',
    moveOrder: 'Premakni to naročilo',
    joins: 'Pridruži se tamkajšnjemu odprtemu računu',
    noOtherTable: 'Ni nobene druge mize.',
    bothPaid:
        'Obe mizi imata delna plačila. Ena mora najprej plačati preostanek.',
    orderPaid: 'Gostje so že plačali več, kot bi ostalo na tem računu, zato tega naročila ni mogoče premakniti.',
    partAll: 'Vse',
    partAmount: 'Znesek',
    partSplit: 'Razdeli enako',
    partLines: 'Izberi postavke',
    less: 'Manj',
    more: 'Več',
    toTake: 'Za prevzem',
    cannotUndo: 'Tega ni mogoče razveljaviti.',
    changed: 'Račun se je spremenil. Znova ga poglejte.',
    gone: 'Ta račun ni več odprt. Plačan je ali premaknjen.',
    currency: 'Ta miza ima odprt račun v drugi valuti.',
    unreachable: 'Strežnik ni dosegljiv. Znova poglejte račun.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    payingOnline: 'Gost pravkar plačuje na spletu',
    payingOnlineAdvice:
        'Gost ta račun pravkar plačuje na spletu. Počakajte trenutek, preden '
        'vzamete denar, sicer bo kdo plačal dvakrat.',
    givenBackUnclear:
        'Strežnik ni dosegljiv. Če je vnos še na seznamu, poskusite znova.',
    givenBack: 'Vrnjeno',
    givenBackOnly: 'Tavern to le umakne s seznama. Denarja ne nakaže nikomur.',
  );

  const BillsStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.empty,
    required this.offline,
    required this.outdated,
    required this.due,
    required this.unclear,
    required this.understood,
    required this.total,
    required this.close,
    required this.notServed,
    required this.someNotServed,
    required this.cash,
    required this.card,
    required this.online,
    required this.cancel,
    required this.moveBill,
    required this.moveOrder,
    required this.joins,
    required this.noOtherTable,
    required this.bothPaid,
    required this.orderPaid,
    required this.partAll,
    required this.partAmount,
    required this.partSplit,
    required this.partLines,
    required this.less,
    required this.more,
    required this.toTake,
    required this.cannotUndo,
    required this.changed,
    required this.gone,
    required this.currency,
    required this.unreachable,
    required this.failed,
    required this.payingOnline,
    required this.payingOnlineAdvice,
    required this.givenBackUnclear,
    required this.givenBack,
    required this.givenBackOnly,
  });

  final String title;
  final String loading;
  final String retry;
  final String empty;
  final String offline;
  final String outdated;
  final String due;
  final String unclear;
  final String understood;
  final String total;
  final String close;
  final String notServed;
  final String someNotServed;
  final String cash;
  final String card;
  final String online;
  final String cancel;
  final String moveBill;
  final String moveOrder;
  final String joins;
  final String noOtherTable;
  final String bothPaid;
  final String orderPaid;
  final String partAll;
  final String partAmount;
  final String partSplit;
  final String partLines;
  final String less;
  final String more;
  final String toTake;
  final String cannotUndo;
  final String changed;
  final String gone;
  final String currency;
  final String unreachable;
  final String failed;

  /// Shown on a bill that a guest is paying on the website.
  final String payingOnline;

  /// Shown when the waiter opens such a bill.
  final String payingOnlineAdvice;

  /// Shown when nobody knows whether money to give back is off the list.
  final String givenBackUnclear;

  /// Label of the button that takes money to give back off the list.
  final String givenBack;

  /// Says what that button does not do.
  final String givenBackOnly;

  /// The texts in the language of the device, or in English.
  static BillsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a table, such as `Table 12, Terrace`.
  String table(BillTableDto table) => _table(table.table);

  String _table(GuestTableDto table) => [
    switch (this) {
      en => 'Table ${table.name}',
      sl => 'Miza ${table.name}',
    },
    ?table.zone,
  ].join(', ');

  /// Says what the whole bill came to, once a part of it is paid.
  String ofTotal(Money total) => switch (this) {
    en => 'of ${price(total)} in all',
    sl => 'od skupaj ${price(total)}',
  };

  /// Says that the money of [payment] is not on any bill.
  String notRecorded(LostPayment payment) {
    final (:request, table: from) = payment;
    final amount = price(request.amount);
    final isCash = request.method == .cash;
    return switch (this) {
      en =>
        '${table(from)}: $amount ${isCash ? 'in cash' : 'by card'} was not '
            'recorded, because the bill had changed. Look at the bills, then '
            'record it again or give it back.',
      sl =>
        '${table(from)}: $amount ${isCash ? 'v gotovini' : 's kartico'} ni '
            'zabeleženo, ker se je račun spremenil. Poglejte račune, nato '
            'znova zabeležite ali vrnite denar.',
    };
  }

  /// Says that a guest has to get [money] back.
  String giveBack(MoneyBackDto money) {
    final amount = price(money.amount);
    final from = '${_table(money.table)}, ${_time(money)}';
    return switch (this) {
      en =>
        '$from: a guest paid $amount online that was no longer due. Give it '
            'back.',
      sl =>
        '$from: gost je na spletu plačal $amount, čeprav ni bilo več treba. '
            'Vrnite mu denar.',
    };
  }

  /// Asks whether [money] is back with the guest.
  String givenBackQuestion(MoneyBackDto money) => switch (this) {
    en => 'Has the guest got ${price(money.amount)} back?',
    sl => 'Je gost dobil nazaj ${price(money.amount)}?',
  };

  /// Says which [money] that is about.
  String givenBackDetails(MoneyBackDto money) =>
      '${_table(money.table)}, ${_time(money)}\n\n$givenBackOnly';

  String _time(MoneyBackDto money) => DateFormat(switch (this) {
    en => 'd MMM, HH:mm',
    sl => 'd. M., HH:mm',
  }).format(money.paidAt.toLocal());

  /// Says how many orders a bill has.
  String orders(int count) => switch (this) {
    en => count == 1 ? '1 order' : '$count orders',
    sl => switch (count % 100) {
      1 => '$count naročilo',
      2 => '$count naročili',
      3 || 4 => '$count naročila',
      _ => '$count naročil',
    },
  };

  /// Names an order by its [number].
  String order(int number) => switch (this) {
    en => 'Order $number',
    sl => 'Naročilo $number',
  };

  /// Says that [what] is at another [table] now.
  String moved(String what, BillTableDto table) => switch (this) {
    en => '$what is now at ${this.table(table)}.',
    sl => '$what je zdaj tu: ${this.table(table)}.',
  };

  /// Names a way to pay.
  String method(PaymentMethod method) => switch (method) {
    .cash => cash,
    .card => card,
    .online => online,
  };

  /// Says how many people still share the bill.
  String people(int count) => switch (this) {
    en => 'People who still pay: $count',
    sl => 'Oseb, ki še plačajo: $count',
  };

  /// Says how many of [item] the guest pays.
  String picked(String item, int count, int quantity) => switch (this) {
    en => '$item: $count of $quantity',
    sl => '$item: $count od $quantity',
  };

  /// Says what one can type while [due] is left to pay.
  String wrongAmount(Money due) => switch (this) {
    en => 'Type an amount up to ${price(due)}.',
    sl => 'Vpišite znesek do ${price(due)}.',
  };

  /// Asks whether to record a payment.
  String takeQuestion(PaymentMethod method, Money amount) => switch (this) {
    en => 'Take ${price(amount)} ${method == .cash ? 'in cash' : 'by card'}?',
    sl =>
      'Prevzamete ${price(amount)} '
          '${method == .cash ? 'v gotovini' : 's kartico'}?',
  };

  /// Agrees to [takeQuestion].
  String take(Money amount) => switch (this) {
    en => 'Take ${price(amount)}',
    sl => 'Prevzemi ${price(amount)}',
  };

  /// Says which payment is recorded.
  String recorded(PaymentMethod method, Money amount) => switch (this) {
    en => 'Recorded: ${price(amount)}, ${this.method(method)}.',
    sl => 'Zabeleženo: ${price(amount)}, ${this.method(method)}.',
  };

  /// Says that the answer to a payment got lost.
  String unknown(PaymentMethod method, Money amount) => switch (this) {
    en =>
      'We do not know whether this was recorded: ${price(amount)}, '
          '${this.method(method)}. Try again before you take more money. It '
          'never counts twice.',
    sl =>
      'Ne vemo, ali je to zabeleženo: ${price(amount)}, '
          '${this.method(method)}. Poskusite znova, preden vzamete več '
          'denarja. Nikoli se ne šteje dvakrat.',
  };

  /// What to tell the waiter about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when error.fieldErrors['bill'] == 'currency' => currency,
    .conflict => changed,
    .notFound => gone,
    _ => failed,
  };

  /// What to tell the waiter if money to give back is still on the list.
  String explainGivenBack(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => givenBackUnclear,
    _ => failed,
  };

  /// What to tell the waiter if a bill, or one order of it, could not move.
  String explainMove(ApiError error, {required bool isOrder}) =>
      error.code == .conflict && error.fieldErrors.containsKey('payments')
      ? (isOrder ? orderPaid : bothPaid)
      : isOrder && error.code == .notFound
      ? changed
      : explain(error);

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

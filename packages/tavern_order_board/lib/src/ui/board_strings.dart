import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum BoardStrings {
  en(
    title: 'Orders',
    loading: 'Loading the orders',
    retry: 'Try again',
    empty: 'No open orders. New ones show up here by themselves.',
    offline:
        'No live connection. The board asks for new orders now and then, and '
        'can be a little behind.',
    outdated: 'We cannot reach the server. These orders may be out of date.',
    soundOn: 'Turn the sound off',
    soundOff: 'Turn the sound on',
    placed: 'New',
    accepted: 'In progress',
    ready: 'Ready',
    accept: 'Accept',
    markReady: 'Ready',
    serve: 'Served',
    handOver: 'Collected',
    more: 'More',
    cancelOrder: 'Cancel order',
    cancelQuestion:
        'The guest sees that the order was cancelled. You cannot undo this.',
    keep: 'Keep it',
    total: 'Total',
    now: 'Just now',
    tooLate: 'Someone else has already moved this order on.',
    paid:
        'Guests have already paid for this order. First undo the payment or '
        'give the money back, under Bills.',
    gone: 'This order is gone.',
    unreachable: 'We could not reach the server. Look at the order again.',
    failed: 'Something went wrong. Try again.',
    callsWaiter: 'Calls the waiter',
    asksForBill: 'Asks for the bill',
    done: 'Done',
    callFailed: 'We could not mark this as done. Try again.',
    takeaway: 'Takeaway',
    takeawayLoading: 'Checking whether guests can order.',
    takeawayOpen: 'Guests can order without a table.',
    takeawayClosed:
        'The venue is closed, so guests cannot order without a table.',
    takeawayPaused:
        'Paused. Guests cannot order without a table until you end this.',
    takeawayUnknown: 'We cannot reach the server.',
    pauseTakeaway: 'Pause',
    resumeTakeaway: 'Take orders again',
    takeawayNotChanged: 'We could not change this. Try again.',
  ),
  sl(
    title: 'Naročila',
    loading: 'Nalaganje naročil',
    retry: 'Poskusi znova',
    empty: 'Ni odprtih naročil. Nova se tu pokažejo sama.',
    offline:
        'Ni žive povezave. Tabla občasno preveri, ali so nova naročila, in '
        'lahko malo zamuja.',
    outdated: 'Strežnik ni dosegljiv. Ta naročila so morda zastarela.',
    soundOn: 'Izklopi zvok',
    soundOff: 'Vklopi zvok',
    placed: 'Nova',
    accepted: 'V pripravi',
    ready: 'Pripravljena',
    accept: 'Sprejmi',
    markReady: 'Pripravljeno',
    serve: 'Postreženo',
    handOver: 'Prevzeto',
    more: 'Več',
    cancelOrder: 'Prekliči naročilo',
    cancelQuestion:
        'Gost vidi, da je naročilo preklicano. Tega ni mogoče razveljaviti.',
    keep: 'Obdrži',
    total: 'Skupaj',
    now: 'Pravkar',
    tooLate: 'To naročilo je že premaknil nekdo drug.',
    paid:
        'Gostje so to naročilo že plačali. Najprej razveljavite plačilo ali '
        'vrnite denar, pod Računi.',
    gone: 'Tega naročila ni več.',
    unreachable: 'Strežnik ni dosegljiv. Znova poglejte naročilo.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    callsWaiter: 'Kliče natakarja',
    asksForBill: 'Prosi za račun',
    done: 'Urejeno',
    callFailed: 'Tega nismo mogli označiti kot urejeno. Poskusite znova.',
    takeaway: 'Za s seboj',
    takeawayLoading: 'Preverjamo, ali gostje lahko naročajo.',
    takeawayOpen: 'Gostje lahko naročajo brez mize.',
    takeawayClosed: 'Lokal je zaprt, zato gostje ne morejo naročati brez mize.',
    takeawayPaused: 'Ustavljeno. Dokler tega ne končate, gostje ne morejo naročati brez mize.',
    takeawayUnknown: 'Strežnik ni dosegljiv.',
    pauseTakeaway: 'Začasno ustavi',
    resumeTakeaway: 'Spet sprejemaj naročila',
    takeawayNotChanged: 'Tega nismo mogli spremeniti. Poskusite znova.',
  );

  const BoardStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.empty,
    required this.offline,
    required this.outdated,
    required this.soundOn,
    required this.soundOff,
    required this.placed,
    required this.accepted,
    required this.ready,
    required this.accept,
    required this.markReady,
    required this.serve,
    required this.handOver,
    required this.more,
    required this.cancelOrder,
    required this.cancelQuestion,
    required this.keep,
    required this.total,
    required this.now,
    required this.tooLate,
    required this.paid,
    required this.gone,
    required this.unreachable,
    required this.failed,
    required this.callsWaiter,
    required this.asksForBill,
    required this.done,
    required this.callFailed,
    required this.takeaway,
    required this.takeawayLoading,
    required this.takeawayOpen,
    required this.takeawayClosed,
    required this.takeawayPaused,
    required this.takeawayUnknown,
    required this.pauseTakeaway,
    required this.resumeTakeaway,
    required this.takeawayNotChanged,
  });

  final String title;
  final String loading;
  final String retry;
  final String empty;
  final String offline;
  final String outdated;

  /// On the button while the sound is on.
  final String soundOn;

  /// On the button while the sound is off.
  final String soundOff;
  final String placed;
  final String accepted;
  final String ready;
  final String accept;
  final String markReady;
  final String serve;

  /// The same for an order that a guest collects.
  final String handOver;
  final String more;
  final String cancelOrder;
  final String cancelQuestion;
  final String keep;
  final String total;
  final String now;
  final String tooLate;
  final String paid;
  final String gone;
  final String unreachable;
  final String failed;
  final String callsWaiter;
  final String asksForBill;

  /// On the button that finishes a call.
  final String done;
  final String callFailed;
  final String takeaway;
  final String takeawayLoading;
  final String takeawayOpen;
  final String takeawayClosed;
  final String takeawayPaused;
  final String takeawayUnknown;
  final String pauseTakeaway;
  final String resumeTakeaway;
  final String takeawayNotChanged;

  /// The texts in the language of the device, or in English.
  static BoardStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a table, such as `Table 12, Terrace`, or who collects an order.
  String table(GuestTableDto table) => [
    switch (this) {
      en =>
        table.isTakeaway ? 'Takeaway: ${table.name}' : 'Table ${table.name}',
      sl =>
        table.isTakeaway ? 'Za s seboj: ${table.name}' : 'Miza ${table.name}',
    },
    ?table.zone,
  ].join(', ');

  /// Names an order by its [number].
  String order(int number) => switch (this) {
    en => 'Order $number',
    sl => 'Naročilo $number',
  };

  /// Says that staff have taken [line] off its order, with its options, because
  /// the same item can be there twice.
  String removed(OrderLineDto line) {
    final what = [
      '${line.quantity} × ${line.name.resolve(name)}',
      for (final option in line.options) option.resolve(name),
    ].join(', ');
    return switch (this) {
      en => 'Removed: $what',
      sl => 'Odstranjeno: $what',
    };
  }

  /// Says which staff member took an order.
  String takenBy(String name) => switch (this) {
    en => 'taken by $name',
    sl => 'sprejeto: $name',
  };

  /// Says what a guest wants who calls.
  String call(TableCallKind kind) => switch (kind) {
    .waiter => callsWaiter,
    .bill => asksForBill,
  };

  /// Says how long ago an order or a call came in.
  String age(Duration age) => switch (age.inMinutes) {
    < 1 => now,
    final minutes when minutes < 60 => switch (this) {
      en => '$minutes min ago',
      sl => 'pred $minutes min',
    },
    final minutes => switch (this) {
      en => '${minutes ~/ 60} h ${minutes % 60} min ago',
      sl => 'pred ${minutes ~/ 60} h ${minutes % 60} min',
    },
  };

  /// What to tell the waiter about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when error.fieldErrors.containsKey('payments') => paid,
    .conflict => tooLate,
    .notFound => gone,
    _ => failed,
  };

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../floor_table.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum FloorStrings {
  en(
    title: 'Floor',
    loading: 'Loading the tables',
    retry: 'Try again',
    empty: 'There are no tables yet. An admin can add them under Tables.',
    offline: 'No live connection. The tables can be a little behind.',
    outdated: 'We cannot reach the server. This may be out of date.',
    unreachable: 'We could not load the tables.',
    noZone: 'No zone',
    notOnPlan: 'Not on the floor plan',
    calling: 'Calling now',
    hint: 'Choose a table to see its bill and calls.',
    reserved: 'Reserved soon',
    free: 'No open bill',
    hasBill: 'Open bill',
    openBill: 'Open the bill',
    close: 'Close',
    done: 'Done',
    callsWaiter: 'Calls the waiter',
    asksForBill: 'Asks for the bill',
    callFailed: 'We could not mark this as done. Try again.',
  ),
  sl(
    title: 'Prostor',
    loading: 'Nalaganje miz',
    retry: 'Poskusi znova',
    empty: 'Ni še nobene mize. Skrbnik jih lahko doda v razdelku Tables.',
    offline: 'Ni žive povezave. Mize lahko malo zamujajo.',
    outdated: 'Strežnik ni dosegljiv. To je morda zastarelo.',
    unreachable: 'Miz ni bilo mogoče naložiti.',
    noZone: 'Brez območja',
    notOnPlan: 'Ni na tlorisu',
    calling: 'Zdaj kličejo',
    hint: 'Izberite mizo, da vidite njen račun in klice.',
    reserved: 'Kmalu rezervirana',
    free: 'Ni odprtega računa',
    hasBill: 'Odprt račun',
    openBill: 'Odpri račun',
    close: 'Zapri',
    done: 'Urejeno',
    callsWaiter: 'Kliče natakarja',
    asksForBill: 'Prosi za račun',
    callFailed: 'Tega nismo mogli označiti kot urejeno. Poskusite znova.',
  );

  const FloorStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.empty,
    required this.offline,
    required this.outdated,
    required this.unreachable,
    required this.noZone,
    required this.notOnPlan,
    required this.calling,
    required this.hint,
    required this.reserved,
    required this.free,
    required this.hasBill,
    required this.openBill,
    required this.close,
    required this.done,
    required this.callsWaiter,
    required this.asksForBill,
    required this.callFailed,
  });

  final String title;
  final String loading;
  final String retry;
  final String empty;
  final String offline;
  final String outdated;
  final String unreachable;
  final String noZone;
  final String notOnPlan;
  final String calling;
  final String hint;
  final String reserved;
  final String free;
  final String hasBill;
  final String openBill;
  final String close;
  final String done;
  final String callsWaiter;
  final String asksForBill;
  final String callFailed;

  /// The texts in the language of the device, or in English.
  static FloorStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a table, such as `Table 12, Terrace`.
  String table(GuestTableDto table) => [
    switch (this) {
      en => 'Table ${table.name}',
      sl => 'Miza ${table.name}',
    },
    ?table.zone,
  ].join(', ');

  /// Says what a guest wants who calls.
  String call(TableCallKind kind) => switch (kind) {
    .waiter => callsWaiter,
    .bill => asksForBill,
  };

  /// Says what a guest wants, and since when.
  String callSince(TableCallDto call) {
    final time = DateFormat('HH:mm').format(call.calledAt.toLocal());
    return '${this.call(call.kind)} (${switch (this) {
      en => 'since $time',
      sl => 'od $time',
    }})';
  }

  /// Says who comes, such as `Reserved for 19:30: Ana, 4 people`. The venue's
  /// clock shows [now].
  String reservation(ReservationDto reservation, {required DateTime now}) {
    final ReservationDto(:at, :guests, :name) = reservation;
    final time = OpeningPeriod.formatTime(at.hour * 60 + at.minute);
    final isTomorrow = at.day != now.day && at.isAfter(now);
    return switch (this) {
      en =>
        'Reserved for ${isTomorrow ? 'tomorrow, ' : ''}$time: $name, '
            '${guests == 1 ? '1 person' : '$guests people'}',
      sl =>
        'Rezervirano ${isTomorrow ? 'jutri ' : ''}ob $time: $name, število oseb: $guests',
    };
  }

  /// Says what is left to pay of [bill].
  String due(BillDto bill) => switch (this) {
    en => 'Left to pay: ${_price(bill.due)}',
    sl => 'Še za plačilo: ${_price(bill.due)}',
  };

  /// Says all about a table to somebody who does not see the plan.
  String describe(FloorTable table) => [
    this.table(table.table.table),
    for (final call in table.calls) this.call(call.kind),
    if (table.bill == null) free else hasBill,
    if (table.isReserved) reserved,
  ].join('. ');

  /// Formats [money] the way this language writes it.
  String _price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

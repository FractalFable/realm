import 'dart:math';

import 'package:intl/intl.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Texts of guest ordering. They move to `realm_l10n` once that package exists.
enum OrderStrings {
  en(
    add: 'Add',
    cart: 'Your order',
    open: 'View order',
    checkArrived: 'Did your order arrive? Check',
    empty: 'Your order is empty.',
    note: 'Note for the staff',
    noteHint: 'For example: no ice',
    noteTooLong: 'The note is too long.',
    total: 'Total',
    place: 'Place order',
    sending: 'Sending your order',
    unsure:
        'We did not get an answer, so your order may or may not have arrived. '
        'Send it again to find out. You will not get it twice.',
    sendAgain: 'Send again',
    menuChanged:
        'The menu has changed: something is sold out or has a new price. '
        'Please check your order and place it again.',
    tableGone:
        'The code of your table is no longer valid. Please ask our staff.',
    refused: 'We could not take this order. Please ask our staff.',
    myOrders: 'Your orders',
    unknownTable:
        'You cannot order with this code, because it is no longer valid. '
        'Please ask our staff.',
    tableFailed: 'We could not find your table, so you cannot order yet.',
    retry: 'Try again',
    callWaiter: 'Call the waiter',
    waiterComes: 'The waiter is on the way',
    askForBill: 'Ask for the bill',
    billComes: 'The bill is on the way',
    calledTooOften:
        'You have called several times already. Please wait a minute.',
    callFailed: 'We could not reach our staff. Please try again.',
  ),
  sl(
    add: 'Dodaj',
    cart: 'Vaše naročilo',
    open: 'Poglej naročilo',
    checkArrived: 'Je naročilo prispelo? Preveri',
    empty: 'Vaše naročilo je prazno.',
    note: 'Opomba za osebje',
    noteHint: 'Na primer: brez ledu',
    noteTooLong: 'Opomba je predolga.',
    total: 'Skupaj',
    place: 'Oddaj naročilo',
    sending: 'Pošiljanje naročila',
    unsure:
        'Odgovora nismo dobili, zato ne vemo, ali je naročilo prispelo. '
        'Pošljite ga znova, da preverite. Ne boste ga dobili dvakrat.',
    sendAgain: 'Pošlji znova',
    menuChanged:
        'Meni se je spremenil: nekaj je razprodano ali ima novo ceno. '
        'Preverite naročilo in ga oddajte znova.',
    tableGone: 'Koda vaše mize ne velja več. Obrnite se na osebje.',
    refused: 'Tega naročila nismo mogli sprejeti. Obrnite se na osebje.',
    myOrders: 'Vaša naročila',
    unknownTable:
        'S to kodo ne morete naročiti, ker ne velja več. '
        'Obrnite se na osebje.',
    tableFailed: 'Vaše mize nismo našli, zato še ne morete naročiti.',
    retry: 'Poskusi znova',
    callWaiter: 'Pokliči natakarja',
    waiterComes: 'Natakar prihaja',
    askForBill: 'Prosi za račun',
    billComes: 'Račun prihaja',
    calledTooOften: 'Klicali ste že večkrat. Počakajte minuto.',
    callFailed: 'Osebja nismo mogli poklicati. Poskusite znova.',
  );

  const OrderStrings({
    required this.add,
    required this.cart,
    required this.open,
    required this.checkArrived,
    required this.empty,
    required this.note,
    required this.noteHint,
    required this.noteTooLong,
    required this.total,
    required this.place,
    required this.sending,
    required this.unsure,
    required this.sendAgain,
    required this.menuChanged,
    required this.tableGone,
    required this.refused,
    required this.myOrders,
    required this.unknownTable,
    required this.tableFailed,
    required this.retry,
    required this.callWaiter,
    required this.waiterComes,
    required this.askForBill,
    required this.billComes,
    required this.calledTooOften,
    required this.callFailed,
  });

  /// Label of the button that puts an item in the cart.
  final String add;

  /// Title of the cart page.
  final String cart;

  /// Label of the bar that opens the cart.
  final String open;

  /// Label of the same bar after there was no answer.
  final String checkArrived;

  /// Shown when nothing is left in the cart.
  final String empty;

  /// Label of the note.
  final String note;

  /// Example of a note.
  final String noteHint;

  /// Shown under a note that the server would refuse.
  final String noteTooLong;

  /// Label before the total.
  final String total;

  /// Label of the button that orders.
  final String place;

  /// Read aloud while the order is on its way.
  final String sending;

  /// Shown after there was no answer.
  final String unsure;

  /// Label of the button that sends the same order again.
  final String sendAgain;

  /// Shown when the menu is not what the guest saw.
  final String menuChanged;

  /// Shown when the table got a new code in the meantime.
  final String tableGone;

  /// Shown when the server refused for any other reason.
  final String refused;

  /// Title of the page with the guest's orders.
  final String myOrders;

  /// Shown on the menu when the scanned code belongs to no table.
  final String unknownTable;

  /// Shown on the menu when the table could not be loaded.
  final String tableFailed;

  /// Label of the button that looks for the table again.
  final String retry;

  /// Label of the button that calls the waiter.
  final String callWaiter;

  /// Label of the same button until the waiter has been there.
  final String waiterComes;

  /// Label of the button that asks for the bill.
  final String askForBill;

  /// Label of the same button until the bill has come.
  final String billComes;

  /// Shown when the server holds the table back for a while.
  final String calledTooOften;

  /// Shown when a call failed for any other reason.
  final String callFailed;

  /// The texts for [languageCode], or the English ones.
  static OrderStrings fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;

  /// Names a table, such as `Table 12, Terrace`.
  String table(GuestTableDto table) => [
    switch (this) {
      en => 'Table ${table.name}',
      sl => 'Miza ${table.name}',
    },
    ?table.zone,
  ].join(', ');

  /// Names an order by its [number].
  String order(int number) => switch (this) {
    en => 'Order $number',
    sl => 'Naročilo $number',
  };

  /// Says where an order stands.
  String status(OrderStatus status) => switch ((this, status)) {
    (en, .placed) => 'Sent',
    (en, .accepted) => 'Being prepared',
    (en, .ready) => 'Ready',
    (en, .served) => 'Served',
    (en, .cancelled) => 'Cancelled',
    (sl, .placed) => 'Poslano',
    (sl, .accepted) => 'V pripravi',
    (sl, .ready) => 'Pripravljeno',
    (sl, .served) => 'Postreženo',
    (sl, .cancelled) => 'Preklicano',
  };

  /// Read aloud on the button for one less of [item].
  String less(String item) => switch (this) {
    en => 'One less: $item',
    sl => 'En manj: $item',
  };

  /// Read aloud on the button for one more of [item].
  String more(String item) => switch (this) {
    en => 'One more: $item',
    sl => 'En več: $item',
  };

  /// Label of the button for a call of this [kind].
  String call(TableCallKind kind, {required bool isOpen}) => switch (kind) {
    .waiter => isOpen ? waiterComes : callWaiter,
    .bill => isOpen ? billComes : askForBill,
  };

  /// Says why a call did not reach the staff.
  String explainCall(ApiError error) => switch (error.code) {
    .rateLimited => calledTooOften,
    .notFound => tableGone,
    _ => callFailed,
  };

  /// Says why the server refused an order.
  String explain(ApiError error) => switch (error.code) {
    .conflict => menuChanged,
    .notFound => tableGone,
    _ => refused,
  };

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

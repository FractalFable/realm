import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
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
    canUndo: 'After a mistake, you can undo this until it is in a cash report.',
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
    paidBills: 'Paid bills',
    noPaidBills: 'No bill is paid yet.',
    older: 'Show older ones',
    refresh: 'Refresh',
    undo: 'Undo',
    undoOnly:
        'Only if the guest did not pay this, such as after a tap on the wrong '
        'button. It is then left to pay again.',
    undoOpen: 'If the guest gets money back, do not undo this. Record a refund under “Paid bills” once the bill is paid.',
    undoReopens:
        'The bill opens again. If the till has made its receipt already, '
        '“Receipts” tells you what to cancel there. If the guest gets money '
        'back, record a refund instead.',
    refundReceipt: 'If the till has made a receipt for this bill, you also have to correct it there. “Receipts” tells you what to do.',
    refund: 'Refund',
    refundSave: 'Record refund',
    refundUnknown:
        'We do not know whether this was recorded. Try again before you give '
        'any money back. It never counts twice.',
    reason: 'Reason',
    reasonHint: 'Such as: cold soup',
    wrongReason: 'Enter one line with up to $maxRefundReasonLength characters.',
    refundByHand:
        'Give the guest the money yourself: Tavern only records it. The bill '
        'stays paid, and you cannot change this later.',
    refundOnline:
        'Send the money in the payment service’s own portal: Tavern only '
        'records it. The bill stays paid, and you cannot change this later.',
    counted:
        'This payment is in a cash report, so it cannot be undone. Once the '
        'bill is paid, you can record a refund instead.',
    hasRefunds: 'Guests already got money back for this bill, so its payments cannot be undone.',
    wasOnline: 'The guest paid this online, so it cannot be undone. Once the bill is paid, you can record a refund instead.',
    receiptPending: 'The till is making the receipt, or nobody knows whether it did. Look under “Receipts”, then try again.',
    tableTaken: 'The table has another open bill by now. Close that first, then try again.',
    tableGone: 'The table is no longer there, so its bill cannot open again. Record a refund instead.',
    lessLeft: 'Less than this is left of the payment. Look at the bill again.',
    remove: 'Remove',
    removeAdvice: 'Nobody has to pay for it then. Guests see in their app that it was removed, and you cannot undo this.',
    removeInMaking:
        'Tell the bar or the kitchen if somebody may be making it already.',
    removeLast: 'Nothing else is left of this order, so it will be cancelled.',
    removePaid: 'The guests have already paid for more than what would stay on this bill, so this cannot be removed. Undo a payment first, or record a refund once the bill is paid.',
    discount: 'Discount',
    discountAdvice: 'It is off what things cost when they were ordered. What guests order later costs the same as always.',
    percentOff: 'How much less, in percent',
    wrongPercent: 'Enter a whole number from 1 to 100.',
    noDiscount: 'No discount',
    discountPaid: 'The guests have already paid more than this bill would come to. Undo a payment first, or record a refund once the bill is paid.',
    discountAll: 'Nothing is left to pay then. The bill closes once everything is served, and you cannot take this back after that.',
    reversalUnclear:
        'We could not reach the server. Look at the bill before you try again.',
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
    canUndo:
        'Če se zmotite, lahko to razveljavite, dokler ni v zaključku blagajne.',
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
    paidBills: 'Plačani računi',
    noPaidBills: 'Noben račun še ni plačan.',
    older: 'Pokaži starejše',
    refresh: 'Osveži',
    undo: 'Razveljavi',
    undoOnly:
        'Samo če gost tega ni plačal, na primer po dotiku napačnega gumba. '
        'Znesek je potem spet za plačilo.',
    undoOpen: 'Če gost dobi denar nazaj, tega ne razveljavite. Ko je račun plačan, zabeležite vračilo pod »Plačani računi«.',
    undoReopens:
        'Račun se znova odpre. Če je blagajna zanj že izdala račun, pod '
        '»Receipts« piše, kaj morate tam stornirati. Če gost dobi denar '
        'nazaj, raje zabeležite vračilo.',
    refundReceipt: 'Če je blagajna za ta račun že izdala davčni račun, ga morate popraviti tudi tam. Pod »Receipts« piše, kaj morate narediti.',
    refund: 'Vračilo',
    refundSave: 'Zabeleži vračilo',
    refundUnknown:
        'Ne vemo, ali je to zabeleženo. Poskusite znova, preden vrnete denar. '
        'Nikoli se ne šteje dvakrat.',
    reason: 'Razlog',
    reasonHint: 'Na primer: hladna juha',
    wrongReason: 'Vnesite eno vrstico z največ $maxRefundReasonLength znaki.',
    refundByHand:
        'Denar gostu vrnite sami: Tavern vračilo le zabeleži. Račun ostane '
        'plačan, vračila pa pozneje ni mogoče spremeniti.',
    refundOnline:
        'Denar nakažite v portalu plačilne storitve: Tavern vračilo le '
        'zabeleži. Račun ostane plačan, vračila pa pozneje ni mogoče '
        'spremeniti.',
    counted:
        'To plačilo je v zaključku blagajne, zato ga ni mogoče razveljaviti. '
        'Ko je račun plačan, lahko namesto tega zabeležite vračilo.',
    hasRefunds: 'Gostje so za ta račun že dobili denar nazaj, zato plačil ni mogoče razveljaviti.',
    wasOnline: 'Gost je to plačal na spletu, zato tega ni mogoče razveljaviti. Ko je račun plačan, lahko namesto tega zabeležite vračilo.',
    receiptPending: 'Blagajna pravkar izdaja račun ali pa ni jasno, ali ga je izdala. Poglejte pod »Receipts« in poskusite znova.',
    tableTaken: 'Miza ima zdaj drug odprt račun. Najprej zaprite tega in poskusite znova.',
    tableGone: 'Te mize ni več, zato se njen račun ne more znova odpreti. Namesto tega zabeležite vračilo.',
    lessLeft: 'Od plačila je ostalo manj. Znova poglejte račun.',
    remove: 'Odstrani',
    removeAdvice: 'Tega potem nihče ne plača. Gostje v svoji aplikaciji vidijo, da je odstranjeno, in tega ne morete razveljaviti.',
    removeInMaking: 'Povejte v baru ali kuhinji, če to morda že pripravljajo.',
    removeLast: 'Od tega naročila ne ostane nič drugega, zato bo preklicano.',
    removePaid: 'Gostje so že plačali več, kot bi ostalo na tem računu, zato tega ni mogoče odstraniti. Najprej razveljavite plačilo ali zabeležite vračilo, ko je račun plačan.',
    discount: 'Popust',
    discountAdvice: 'Popust velja na ceno ob naročilu. Kar gostje naročijo pozneje, stane enako kot vedno.',
    percentOff: 'Koliko manj, v odstotkih',
    wrongPercent: 'Vnesite celo število od 1 do 100.',
    noDiscount: 'Brez popusta',
    discountPaid: 'Gostje so že plačali več, kot bi znašal ta račun. Najprej razveljavite plačilo ali zabeležite vračilo, ko je račun plačan.',
    discountAll: 'Potem ni treba plačati ničesar. Račun se zapre, ko je vse postreženo, in tega potem ne morete več preklicati.',
    reversalUnclear:
        'Strežnik ni dosegljiv. Poglejte račun, preden poskusite znova.',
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
    required this.canUndo,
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
    required this.paidBills,
    required this.noPaidBills,
    required this.older,
    required this.refresh,
    required this.undo,
    required this.undoOnly,
    required this.undoOpen,
    required this.undoReopens,
    required this.refundReceipt,
    required this.refund,
    required this.refundSave,
    required this.refundUnknown,
    required this.reason,
    required this.reasonHint,
    required this.wrongReason,
    required this.refundByHand,
    required this.refundOnline,
    required this.counted,
    required this.hasRefunds,
    required this.wasOnline,
    required this.receiptPending,
    required this.tableTaken,
    required this.tableGone,
    required this.lessLeft,
    required this.reversalUnclear,
    required this.remove,
    required this.removeAdvice,
    required this.removeInMaking,
    required this.removeLast,
    required this.removePaid,
    required this.discount,
    required this.discountAdvice,
    required this.percentOff,
    required this.wrongPercent,
    required this.noDiscount,
    required this.discountPaid,
    required this.discountAll,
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
  final String canUndo;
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

  final String paidBills;
  final String noPaidBills;
  final String older;
  final String refresh;
  final String undo;
  final String undoOnly;
  final String undoOpen;
  final String undoReopens;
  final String refundReceipt;
  final String refund;
  final String refundSave;
  final String refundUnknown;
  final String reason;
  final String reasonHint;
  final String wrongReason;
  final String refundByHand;
  final String refundOnline;
  final String counted;
  final String hasRefunds;
  final String wasOnline;
  final String receiptPending;
  final String tableTaken;
  final String tableGone;
  final String lessLeft;
  final String reversalUnclear;
  final String remove;
  final String removeAdvice;
  final String removeInMaking;
  final String removeLast;
  final String removePaid;
  final String discount;
  final String discountAdvice;
  final String percentOff;
  final String wrongPercent;
  final String noDiscount;
  final String discountPaid;
  final String discountAll;

  /// The texts in the language of the device, or in English.
  static BillsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a table, such as `Table 12, Terrace`.
  String table(BillTableDto table) => guestTable(table.table);

  /// Names a table as it was called at some time, or who collects an order.
  String guestTable(GuestTableDto table) => [
    switch (this) {
      en =>
        table.isTakeaway ? 'Takeaway: ${table.name}' : 'Table ${table.name}',
      sl =>
        table.isTakeaway ? 'Za s seboj: ${table.name}' : 'Miza ${table.name}',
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
    final from = '${guestTable(money.table)}, ${time(money.paidAt)}';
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
      '${guestTable(money.table)}, ${time(money.paidAt)}\n\n$givenBackOnly';

  /// Writes a [moment] in the time of the device.
  String time(DateTime moment) => DateFormat(switch (this) {
    en => 'd MMM, HH:mm',
    sl => 'd. M., HH:mm',
  }).format(moment.toLocal());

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

  /// Names a line of an order, with what the guest picked below it.
  String line(OrderLineDto line) => [
    '${line.quantity} × ${line.name.resolve(name)}',
    if (line.options.isNotEmpty)
      [for (final option in line.options) option.resolve(name)].join(', '),
  ].join('\n');

  /// The [line], and what it would cost without a discount.
  String lineOnBill(OrderLineDto line) => [
    this.line(line),
    if (line.fullPrice case Money(:final minorUnits, :final currencyCode))
      insteadOf(
        Money(
          minorUnits: minorUnits * line.quantity,
          currencyCode: currencyCode,
        ),
      ),
    if (line.percentOff case final percent?) discounted(percent),
  ].join('\n');

  /// Says that something cost [price] before a discount.
  String insteadOf(Money price) => switch (this) {
    en => 'instead of ${this.price(price)}',
    sl => 'namesto ${this.price(price)}',
  };

  /// Names the item of [line] in a row, with its options, because the same item
  /// can be there twice.
  String item(OrderLineDto line) => [
    line.name.resolve(name),
    for (final option in line.options) option.resolve(name),
  ].join(', ');

  /// Asks how many of [item] to remove.
  String removeQuestion(String item) => switch (this) {
    en => 'Remove $item?',
    sl => 'Odstranite: $item?',
  };

  /// Agrees to [removeQuestion], for pieces that cost [price] in all.
  String removeFor(Money price) => '$remove (${this.price(price)})';

  /// Says that [line] is no longer on its order.
  String removed(OrderLineDto line) => switch (this) {
    en => 'Removed: ${this.line(line)}',
    sl => 'Odstranjeno: ${this.line(line)}',
  };

  /// What to tell the waiter if something could not be removed.
  String explainRemoval(ApiError error) => switch (error.fieldErrors) {
    {'payments': _} => removePaid,
    {'bill': 'closed'} => gone,
    _ => error.code == .notFound ? changed : explain(error),
  };

  /// What a bill comes to with a discount that somebody is about to give.
  String billWouldBe(Money total) => switch (this) {
    en => 'The bill then comes to ${price(total)}.',
    sl => 'Račun potem znaša ${price(total)}.',
  };

  /// Says that a discount is on the bill, or with 0 that it is gone.
  String discounted(int percentOff) => switch (this) {
    _ when percentOff == 0 => noDiscount,
    _ => '$discount: $percentOff %',
  };

  /// What to tell the waiter if a discount was not possible.
  String explainDiscount(ApiError error) => switch (error.fieldErrors) {
    {'payments': _} => discountPaid,
    {'bill': 'closed'} => gone,
    _ => error.code == .notFound ? changed : explain(error),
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

  /// Asks whether to undo a payment.
  String undoQuestion(PaymentDto payment) => switch (this) {
    en => 'Undo ${price(payment.amount)}, ${method(payment.method)}?',
    sl => 'Razveljavite ${price(payment.amount)}, ${method(payment.method)}?',
  };

  /// Says that a payment of [amount] is undone.
  String undone(Money amount) => switch (this) {
    en => 'Undone: ${price(amount)}.',
    sl => 'Razveljavljeno: ${price(amount)}.',
  };

  /// Says that a payment of [amount] is undone, and where its bill is now.
  String reopened(Money amount) => switch (this) {
    en => '${undone(amount)} The bill is open again.',
    sl => '${undone(amount)} Račun je znova odprt.',
  };

  /// Says how much guests got back of a payment.
  String refunded(Money amount) => switch (this) {
    en => 'Given back: ${price(amount)}',
    sl => 'Vrnjeno: ${price(amount)}',
  };

  /// Says how much guests can get back.
  String refundOf(PaymentMethod method, Money left) => switch (this) {
    en => '${this.method(method)}, up to ${price(left)}',
    sl => '${this.method(method)}, do ${price(left)}',
  };

  /// Says what staff do themselves when money goes back by [method].
  String refundAdvice(PaymentMethod method) =>
      method == .online ? refundOnline : refundByHand;

  /// Says which refund is recorded.
  String refundRecorded(PaymentMethod method, Money amount) => switch (this) {
    en => 'Refund recorded: ${price(amount)}, ${this.method(method)}.',
    sl => 'Vračilo zabeleženo: ${price(amount)}, ${this.method(method)}.',
  };

  /// What to tell the waiter if a payment could not be undone or refunded.
  String explainReversal(ApiError error) => switch (error.fieldErrors) {
    {'payment': 'counted'} => counted,
    {'payment': 'refunded'} => hasRefunds,
    {'payment': 'online'} => wasOnline,
    {'receipt': _} => receiptPending,
    {'table': 'taken'} => tableTaken,
    {'table': _} => tableGone,
    {'amount': _} => lessLeft,
    _ => switch (error.code) {
      .networkError || .serviceUnavailable => reversalUnclear,
      .conflict || .notFound => changed,
      _ => failed,
    },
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

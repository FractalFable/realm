import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum CashStrings {
  en(
    title: 'Cash up',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    toCount: 'To count',
    nothing:
        'There is nothing to count. Payments show up here once you take them.',
    own: 'My payments',
    everyone: 'Everyone together',
    ownHint: 'For the money that you have on you.',
    everyoneHint: 'For one drawer that everyone shares.',
    cash: 'Cash taken',
    card: 'Paid by card',
    cashBack: 'Cash given back (already taken off)',
    cardBack: 'Given back by card (already taken off)',
    count: 'Count the cash',
    earlier: 'Earlier reports',
    noReports: 'There are none yet.',
    more: 'Show older ones',
    noName: 'Admin without a name',
    openingFloat: 'Change at the start',
    counted: 'Cash counted, change included',
    byPieces: 'Count notes and coins',
    pieces: 'Notes and coins',
    expected: 'There should be',
    difference: 'Difference',
    exact: 'It matches',
    note: 'Note (optional)',
    noteHint: 'Such as why some cash is missing',
    cannotUndo: 'You cannot change a report later.',
    save: 'Hand in',
    cancel: 'Cancel',
    close: 'Close',
    print: 'Print or save as PDF',
    cannotPrint:
        'The browser did not open the page. Allow pop-ups and try again.',
    countedBy: 'Counted by',
    countedAt: 'Counted at',
    payments: 'Payments',
    span: 'First and last',
    signature: 'Signature',
    person: 'Name',
    invalidAmount: 'Such as 100 or 85.50',
    invalidCount: 'A whole number',
    noPieces: 'Enter how many there are of each. Type 0 if there is no cash.',
    invalidNote:
        'Enter one line with up to $maxCashReportNoteLength characters.',
    changed: 'The payments have changed. Check the new amounts, count again, and hand it in.',
    alreadyCounted: 'These payments are in a report now. Close this and look at the earlier reports.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Zaključek blagajne',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    toCount: 'Za prešteti',
    nothing:
        'Ničesar ni za prešteti. Plačila se tu pokažejo, ko jih prevzamete.',
    own: 'Moja plačila',
    everyone: 'Vsi skupaj',
    ownHint: 'Za denar, ki ga imate pri sebi.',
    everyoneHint: 'Za en predal, ki je skupen vsem.',
    cash: 'Prejeta gotovina',
    card: 'Plačano s kartico',
    cashBack: 'Vrnjena gotovina (že odšteta)',
    cardBack: 'Vrnjeno na kartico (že odšteto)',
    count: 'Preštej gotovino',
    earlier: 'Prejšnja poročila',
    noReports: 'Ni jih še.',
    more: 'Pokaži starejša',
    noName: 'Skrbnik brez imena',
    openingFloat: 'Menjalni denar na začetku',
    counted: 'Prešteta gotovina z menjalnim denarjem',
    byPieces: 'Preštej bankovce in kovance',
    pieces: 'Bankovci in kovanci',
    expected: 'Moralo bi biti',
    difference: 'Razlika',
    exact: 'Se ujema',
    note: 'Opomba (neobvezno)',
    noteHint: 'Na primer, zakaj nekaj gotovine manjka',
    cannotUndo: 'Poročila pozneje ni mogoče spremeniti.',
    save: 'Oddaj',
    cancel: 'Prekliči',
    close: 'Zapri',
    print: 'Natisni ali shrani kot PDF',
    cannotPrint:
        'Brskalnik ni odprl strani. Dovolite pojavna okna in poskusite znova.',
    countedBy: 'Preštel/-a',
    countedAt: 'Prešteto ob',
    payments: 'Plačila',
    span: 'Prvo in zadnje',
    signature: 'Podpis',
    person: 'Ime',
    invalidAmount: 'Na primer 100 ali 85,50',
    invalidCount: 'Celo število',
    noPieces: 'Vnesite, koliko je katerih. Če gotovine ni, vpišite 0.',
    invalidNote: 'Vnesite eno vrstico z največ $maxCashReportNoteLength znaki.',
    changed: 'Plačila so se spremenila. Preverite nove zneske, preštejte znova in oddajte.',
    alreadyCounted: 'Ta plačila so zdaj v poročilu. Zaprite to in poglejte prejšnja poročila.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const CashStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.toCount,
    required this.nothing,
    required this.own,
    required this.everyone,
    required this.ownHint,
    required this.everyoneHint,
    required this.cash,
    required this.card,
    required this.cashBack,
    required this.cardBack,
    required this.count,
    required this.earlier,
    required this.noReports,
    required this.more,
    required this.noName,
    required this.openingFloat,
    required this.counted,
    required this.byPieces,
    required this.pieces,
    required this.expected,
    required this.difference,
    required this.exact,
    required this.note,
    required this.noteHint,
    required this.cannotUndo,
    required this.save,
    required this.cancel,
    required this.close,
    required this.print,
    required this.cannotPrint,
    required this.countedBy,
    required this.countedAt,
    required this.payments,
    required this.span,
    required this.signature,
    required this.person,
    required this.invalidAmount,
    required this.invalidCount,
    required this.noPieces,
    required this.invalidNote,
    required this.changed,
    required this.alreadyCounted,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String toCount;
  final String nothing;
  final String own;
  final String everyone;
  final String ownHint;
  final String everyoneHint;
  final String cash;
  final String card;
  final String cashBack;
  final String cardBack;
  final String count;
  final String earlier;
  final String noReports;
  final String more;
  final String noName;
  final String openingFloat;
  final String counted;
  final String byPieces;
  final String pieces;
  final String expected;
  final String difference;
  final String exact;
  final String note;
  final String noteHint;
  final String cannotUndo;
  final String save;
  final String cancel;
  final String close;
  final String print;
  final String cannotPrint;
  final String countedBy;
  final String countedAt;
  final String payments;
  final String span;
  final String signature;
  final String person;
  final String invalidAmount;
  final String invalidCount;
  final String noPieces;
  final String invalidNote;
  final String changed;
  final String alreadyCounted;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static CashStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a [scope].
  String scope(CashReportScope scope) => switch (scope) {
    .own => own,
    .everyone => everyone,
  };

  /// What went back to guests in [cash] and by [card], with its label. Leaves
  /// out what is nothing.
  List<(String, Money)> givenBack(Money cash, Money card) => [
    for (final (label, back) in [(cashBack, cash), (cardBack, card)])
      if (back.minorUnits > 0) (label, back),
  ];

  /// Says when a [scope] is the right one.
  String scopeHint(CashReportScope scope) => switch (scope) {
    .own => ownHint,
    .everyone => everyoneHint,
  };

  /// Names the report with this [id].
  String report(int id) => switch (this) {
    en => 'Cash report $id',
    sl => 'Zaključek blagajne $id',
  };

  /// Writes a moment in the time of the device, such as `Dec 24, 2026, 16:05`.
  String time(DateTime moment) =>
      '${_date(moment.toLocal())}, ${_clock(moment.toLocal())}';

  /// Writes when the payments in [takings] were recorded. The day is there
  /// twice only if there are two.
  String spanOf(TakingsDto takings) {
    final last = takings.lastAt.toLocal();
    final isOneDay = _date(takings.firstAt.toLocal()) == _date(last);
    return '${time(takings.firstAt)} – ${isOneDay ? _clock(last) : time(last)}';
  }

  String _date(DateTime day) => switch (this) {
    en => const DefaultMaterialLocalizations().formatShortDate(day),
    sl => '${day.day}. ${day.month}. ${day.year}',
  };

  static String _clock(DateTime moment) {
    String digits(int number) => '$number'.padLeft(2, '0');
    return '${digits(moment.hour)}:${digits(moment.minute)}';
  }

  /// Says whether cash is missing.
  String differenceText(Money difference) => switch (difference.minorUnits) {
    0 => exact,
    > 0 => '+${price(difference)}',
    _ => price(difference),
  };

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict => changed,
    .validationFailed when error.fieldErrors.containsKey('note') => invalidNote,
    _ => failed,
  };

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

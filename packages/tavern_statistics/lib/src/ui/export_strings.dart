import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/sales_export_cubit.dart';

/// The texts of the files for the accountant, and of the dialog that saves
/// them. They move to `realm_l10n` like the others.
enum ExportStrings {
  en(
    title: 'Download for the accountant',
    hint:
        'Each file is a spreadsheet for Excel, LibreOffice, or Google Sheets. '
        'It has what went through Tavern, and does not split off VAT.',
    notOver: 'This time is not over yet, so the numbers can still change.',
    kinds: {
      .days: (
        'Sales by day',
        'Orders, sales, and what was paid and given back, by cash, card, and '
            'online',
        'sales-by-day',
      ),
      .items: (
        'Items sold',
        'Everything that was sold, how many, and for how much',
        'items-sold',
      ),
      .cashReports: (
        'Cash reports',
        'Every count that staff handed in, with what is missing or too much',
        'cash-reports',
      ),
    },
    close: 'Close',
    loading: 'Loading',
    saved: 'Downloaded:',
    empty: 'There is nothing to download for this time.',
    notSaved: 'The file could not be saved on this device.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
    date: 'Date',
    currency: 'Currency',
    orders: 'Orders',
    sales: 'Sales',
    paid: {
      .cash: 'Paid in cash',
      .card: 'Paid by card',
      .online: 'Paid online',
    },
    paidTotal: 'Paid in total',
    back: {
      .cash: 'Given back in cash',
      .card: 'Given back by card',
      .online: 'Given back online',
    },
    backTotal: 'Given back in total',
    left: 'Paid minus given back',
    item: 'Item',
    quantity: 'Quantity',
    report: 'Report',
    countedAt: 'Counted at',
    countedBy: 'Counted by',
    noName: 'Admin without a name',
    covers: 'Covers',
    scopes: {.own: 'Own payments', .everyone: 'Everyone together'},
    firstPayment: 'First payment',
    lastPayment: 'Last payment',
    payments: 'Payments',
    cashTaken: 'Cash taken',
    cashBack: 'Cash given back (already taken off)',
    cardTaken: 'Paid by card',
    cardBack: 'Given back by card (already taken off)',
    openingFloat: 'Change at the start',
    expected: 'There should be',
    counted: 'Cash counted, change included',
    difference: 'Difference',
    note: 'Note',
  ),
  sl(
    title: 'Prenos za računovodstvo',
    hint:
        'Vsaka datoteka je preglednica za Excel, LibreOffice ali Google '
        'Preglednice. V njej je, kar je šlo skozi Tavern, brez razčlenitve '
        'DDV.',
    notOver: 'Ta čas se še ni končal, zato se lahko številke še spremenijo.',
    kinds: {
      .days: (
        'Prodaja po dnevih',
        'Naročila, prodaja ter plačano in vrnjeno, z gotovino, s kartico in '
            'prek spleta',
        'prodaja-po-dnevih',
      ),
      .items: (
        'Prodani artikli',
        'Vse, kar je bilo prodano, koliko in za koliko',
        'prodani-artikli',
      ),
      .cashReports: (
        'Zaključki blagajne',
        'Vsako štetje, ki ga je osebje oddalo, z manjkom ali viškom',
        'zakljucki-blagajne',
      ),
    },
    close: 'Zapri',
    loading: 'Nalaganje',
    saved: 'Preneseno:',
    empty: 'Za ta čas ni ničesar za prenos.',
    notSaved: 'Datoteke ni bilo mogoče shraniti v to napravo.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    date: 'Datum',
    currency: 'Valuta',
    orders: 'Naročila',
    sales: 'Prodaja',
    paid: {
      .cash: 'Plačano z gotovino',
      .card: 'Plačano s kartico',
      .online: 'Plačano prek spleta',
    },
    paidTotal: 'Plačano skupaj',
    back: {
      .cash: 'Vrnjeno v gotovini',
      .card: 'Vrnjeno na kartico',
      .online: 'Vrnjeno prek spleta',
    },
    backTotal: 'Vrnjeno skupaj',
    left: 'Plačano minus vrnjeno',
    item: 'Artikel',
    quantity: 'Količina',
    report: 'Zaključek',
    countedAt: 'Prešteto ob',
    countedBy: 'Preštel/-a',
    noName: 'Skrbnik brez imena',
    covers: 'Zajema',
    scopes: {.own: 'Lastna plačila', .everyone: 'Vsi skupaj'},
    firstPayment: 'Prvo plačilo',
    lastPayment: 'Zadnje plačilo',
    payments: 'Plačila',
    cashTaken: 'Prejeta gotovina',
    cashBack: 'Vrnjena gotovina (že odšteta)',
    cardTaken: 'Plačano s kartico',
    cardBack: 'Vrnjeno na kartico (že odšteto)',
    openingFloat: 'Menjalni denar na začetku',
    expected: 'Moralo bi biti',
    counted: 'Prešteta gotovina z menjalnim denarjem',
    difference: 'Razlika',
    note: 'Opomba',
  );

  const ExportStrings({
    required this.title,
    required this.hint,
    required this.notOver,
    required this.kinds,
    required this.close,
    required this.loading,
    required this.saved,
    required this.empty,
    required this.notSaved,
    required this.unreachable,
    required this.failed,
    required this.date,
    required this.currency,
    required this.orders,
    required this.sales,
    required this.paid,
    required this.paidTotal,
    required this.back,
    required this.backTotal,
    required this.left,
    required this.item,
    required this.quantity,
    required this.report,
    required this.countedAt,
    required this.countedBy,
    required this.noName,
    required this.covers,
    required this.scopes,
    required this.firstPayment,
    required this.lastPayment,
    required this.payments,
    required this.cashTaken,
    required this.cashBack,
    required this.cardTaken,
    required this.cardBack,
    required this.openingFloat,
    required this.expected,
    required this.counted,
    required this.difference,
    required this.note,
  });

  final String title;
  final String hint;
  final String notOver;

  /// What each file is called, what is in it, and how its file name starts.
  final Map<ExportKind, (String, String, String)> kinds;
  final String close;
  final String loading;

  /// Stands before the name of the file.
  final String saved;
  final String empty;
  final String notSaved;
  final String unreachable;
  final String failed;
  final String date;
  final String currency;
  final String orders;
  final String sales;
  final Map<PaymentMethod, String> paid;
  final String paidTotal;
  final Map<PaymentMethod, String> back;
  final String backTotal;
  final String left;
  final String item;
  final String quantity;
  final String report;
  final String countedAt;
  final String countedBy;
  final String noName;
  final String covers;
  final Map<CashReportScope, String> scopes;
  final String firstPayment;
  final String lastPayment;
  final String payments;
  final String cashTaken;
  final String cashBack;
  final String cardTaken;
  final String cardBack;
  final String openingFloat;
  final String expected;
  final String counted;
  final String difference;
  final String note;

  /// Whether spreadsheets in this language expect `3,80`.
  bool get hasDecimalComma => this == sl;

  /// The texts in the language of the device, or in English.
  static ExportStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}

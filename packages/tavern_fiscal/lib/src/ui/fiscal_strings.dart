import 'dart:math';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// The texts about receipts. They move to `realm_l10n` once that exists.
enum FiscalStrings {
  en(
    title: 'Fiscal receipts',
    off: 'The till is off, so bills that close now get no fiscal receipt.',
    empty: 'No receipts yet. They appear here once a bill is paid.',
    outdated: 'This may be out of date. We could not reach the server.',
    loading: 'Loading',
    tryAgain: 'Try again',
    waitsForYou: 'Needs you',
    underWay: 'Under way',
    finished: 'Finished',
    queued: 'Waiting for the till',
    sending: 'On its way to the till',
    created: 'In the till, waiting for the tax office',
    issued: 'Issued',
    byHand: 'Taken over by staff',
    credentials:
        'The till does not accept the key, or is not set up. Tavern carries on '
        'by itself once an admin has fixed it.',
    unavailable: 'The till cannot be reached. Tavern keeps trying.',
    unconfirmed:
        'The tax office has not confirmed it yet. Tavern keeps trying.',
    articles:
        'Some items have no article in the till. Tavern sends this by itself '
        'once an admin has set them.',
    mixedPayment:
        'Some or all of this was paid online, and no admin has chosen what the '
        'till calls that. Tavern sends it by itself once they have.',
    refused: 'The till refused this bill.',
    unclear:
        'The till did not answer, so it may have this sale already. Look for '
        'it there. If it is there, take the bill over. If not, send it again.',
    send: 'Send again',
    sooner: 'Try now',
    done: 'Take over',
    notThereTitle: 'Is the sale missing in the till?',
    notThereText:
        'Send it only if you have looked in the till and it is not there. '
        'Otherwise the guest gets two receipts, and the second one has to be '
        'cancelled with the tax office.',
    notThere: 'It is not there, send it',
    doneTitle: 'Take care of this bill in the till yourself?',
    doneText:
        'Tavern then stops sending it. Do nothing in the till until it is '
        'listed as finished here. After that, look for the sale in the till, '
        'and make the receipt only if it is not there.',
    doneInTill:
        'The till has this sale already, so do not make another one. Tavern '
        'stops asking whether the tax office has confirmed it. Check that in '
        'the till.',
    doneConfirm: 'Take over',
    cancel: 'Cancel',
    changed:
        'This has changed meanwhile, so nothing was done. Look at it again '
        'before you do anything in the till.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Davčni računi',
    off:
        'Blagajna je izklopljena, zato računi, ki se zaključijo zdaj, niso '
        'davčno potrjeni.',
    empty: 'Računov še ni. Tukaj se pokažejo, ko je račun plačan.',
    outdated: 'To je morda zastarelo. Strežnik ni dosegljiv.',
    loading: 'Nalaganje',
    tryAgain: 'Poskusi znova',
    waitsForYou: 'Čaka na vas',
    underWay: 'V teku',
    finished: 'Končano',
    queued: 'Čaka na blagajno',
    sending: 'Na poti v blagajno',
    created: 'V blagajni, čaka na davčno upravo',
    issued: 'Izdan',
    byHand: 'Prevzelo osebje',
    credentials:
        'Blagajna ne sprejme ključa ali ni nastavljena. Tavern sam nadaljuje, '
        'ko skrbnik to uredi.',
    unavailable: 'Blagajna ni dosegljiva. Tavern poskuša naprej.',
    unconfirmed: 'Davčna uprava ga še ni potrdila. Tavern poskuša naprej.',
    articles:
        'Nekatere postavke nimajo artikla v blagajni. Tavern račun pošlje '
        'sam, ko jih skrbnik nastavi.',
    mixedPayment:
        'To je bilo v celoti ali delno plačano na spletu, skrbnik pa še ni '
        'izbral, kaj je to v blagajni. Tavern račun pošlje sam, ko to izbere.',
    refused: 'Blagajna je ta račun zavrnila.',
    unclear:
        'Blagajna ni odgovorila, zato to prodajo morda že ima. Poiščite jo '
        'tam. Če je tam, prevzemite račun. Če je ni, ga pošljite znova.',
    send: 'Pošlji znova',
    sooner: 'Poskusi zdaj',
    done: 'Prevzemi',
    notThereTitle: 'Prodaje v blagajni ni?',
    notThereText:
        'Pošljite jo samo, če ste pogledali v blagajno in je tam ni. Sicer '
        'gost dobi dva računa in je treba drugega stornirati pri davčni '
        'upravi.',
    notThere: 'Ni je tam, pošlji',
    doneTitle: 'Boste za ta račun v blagajni poskrbeli sami?',
    doneText:
        'Tavern ga potem ne pošilja več. V blagajni ne naredite ničesar, '
        'dokler tukaj ni med končanimi. Nato prodajo poiščite v blagajni in '
        'račun izdajte samo, če je tam ni.',
    doneInTill:
        'Blagajna to prodajo že ima, zato ne izdajte še ene. Tavern ne bo več '
        'preverjal, ali jo je davčna uprava potrdila. To preverite v '
        'blagajni.',
    doneConfirm: 'Prevzemi',
    cancel: 'Prekliči',
    changed:
        'To se je medtem spremenilo, zato se ni zgodilo nič. Poglejte še '
        'enkrat, preden kaj naredite v blagajni.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const FiscalStrings({
    required this.title,
    required this.off,
    required this.empty,
    required this.outdated,
    required this.loading,
    required this.tryAgain,
    required this.waitsForYou,
    required this.underWay,
    required this.finished,
    required this.queued,
    required this.sending,
    required this.created,
    required this.issued,
    required this.byHand,
    required this.credentials,
    required this.unavailable,
    required this.unconfirmed,
    required this.articles,
    required this.mixedPayment,
    required this.refused,
    required this.unclear,
    required this.send,
    required this.sooner,
    required this.done,
    required this.notThereTitle,
    required this.notThereText,
    required this.notThere,
    required this.doneTitle,
    required this.doneText,
    required this.doneInTill,
    required this.doneConfirm,
    required this.cancel,
    required this.changed,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String off;
  final String empty;
  final String outdated;
  final String loading;
  final String tryAgain;
  final String waitsForYou;
  final String underWay;
  final String finished;
  final String queued;
  final String sending;
  final String created;
  final String issued;
  final String byHand;
  final String credentials;
  final String unavailable;
  final String unconfirmed;
  final String articles;
  final String mixedPayment;
  final String refused;
  final String unclear;
  final String send;
  final String sooner;
  final String done;
  final String notThereTitle;
  final String notThereText;
  final String notThere;
  final String doneTitle;
  final String doneText;
  final String doneInTill;
  final String doneConfirm;
  final String cancel;
  final String changed;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static FiscalStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Where the guests sat.
  String table(String name) => switch (this) {
    en => 'Table $name',
    sl => 'Miza $name',
  };

  /// How far a receipt is.
  String status(FiscalStatus status) => switch (status) {
    .queued => queued,
    .sending => sending,
    .created => created,
    .stopped => waitsForYou,
    .issued => issued,
    .byHand => byHand,
  };

  /// Why a receipt is late, and what to do.
  String problem(FiscalProblem problem) => switch (problem) {
    .credentials => credentials,
    .unavailable => unavailable,
    .unconfirmed => unconfirmed,
    .articles => articles,
    .mixedPayment => mixedPayment,
    .refused => refused,
    .unclear => unclear,
  };

  /// What to tell staff about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict || .notFound => changed,
    _ => failed,
  };

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

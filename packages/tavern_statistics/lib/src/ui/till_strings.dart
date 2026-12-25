import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import 'statistics_strings.dart';

/// The texts about the venue's till. They move to `realm_l10n` like the others.
enum TillStrings {
  en(
    fromTavern: 'Tavern',
    fromTill: 'Till',
    receipts: 'Receipts',
    averageReceipt: 'Average receipt',
    throughTavern: 'Through Tavern',
    onlyInTill: 'Only in the till',
    empty:
        'There are no sales from the till for this time. Those of today come '
        'once the day is over.',
    explanation:
        'This is everything that went through the till, with tax. What Tavern '
        'sent there is a part of it, so do not add the two up. Tavern reads '
        'each day after it is over, and looks for missing days every half '
        'hour. The first time, it reads the last 31 days. A day starts and '
        'ends at midnight.',
    notConnected:
        'There is no key for a till, so Tavern reads nothing new from it.',
    notRead: 'Not read from the till yet:',
    incomplete:
        'The till had nothing or not everything for these days. It was not '
        'ready, or the venue was closed:',
    tooOld: 'Too old to be read from the till, so not here:',
    upToDate: 'Tavern has read all of these days that are over.',
    neverRead: 'Tavern has not read anything from the till yet.',
    lastRead: 'Last read from the till:',
    failed: "The till's sales could not be loaded. Try again.",
    problems: {
      .key: 'The till does not accept the key. Check it under API keys.',
      .unreadableKey:
          'The saved key for the till cannot be read. Enter it again under API '
          'keys.',
      .limit: 'The till takes no more requests just now.',
      .unavailable: 'The till cannot be reached.',
      .failed: 'The till sent something that Tavern cannot read.',
    },
  ),
  sl(
    fromTavern: 'Tavern',
    fromTill: 'Blagajna',
    receipts: 'Računi',
    averageReceipt: 'Povprečni račun',
    throughTavern: 'Prek Taverna',
    onlyInTill: 'Samo v blagajni',
    empty:
        'Za ta čas ni prodaje iz blagajne. Današnja pride, ko je dan končan.',
    explanation:
        'To je vse, kar je šlo skozi blagajno, z davkom. Kar je tja poslal '
        'Tavern, je del tega, zato obojega ne seštevajte. Tavern prebere vsak '
        'dan, ko se konča, in vsake pol ure poišče manjkajoče dni. Prvič '
        'prebere zadnjih 31 dni. Dan se začne in konča ob polnoči.',
    notConnected:
        'Za blagajno ni ključa, zato Tavern iz nje ne bere ničesar novega.',
    notRead: 'Še ni prebrano iz blagajne:',
    incomplete:
        'Blagajna za te dni ni imela ničesar ali ne vsega. Ni še bila '
        'pripravljena ali pa je bil lokal zaprt:',
    tooOld: 'Prestaro za branje iz blagajne, zato manjka:',
    upToDate: 'Tavern je prebral vse končane dni v tem času.',
    neverRead: 'Tavern iz blagajne še ni ničesar prebral.',
    lastRead: 'Zadnje branje iz blagajne:',
    failed: 'Prodaje iz blagajne ni bilo mogoče naložiti. Poskusite znova.',
    problems: {
      .key: 'Blagajna ne sprejme ključa. Preverite ga med ključi API.',
      .unreadableKey:
          'Shranjenega ključa za blagajno ni mogoče prebrati. Znova ga vnesite '
          'med ključi API.',
      .limit: 'Blagajna trenutno ne sprejema več zahtev.',
      .unavailable: 'Blagajna ni dosegljiva.',
      .failed: 'Blagajna je poslala nekaj, česar Tavern ne zna prebrati.',
    },
  );

  const TillStrings({
    required this.fromTavern,
    required this.fromTill,
    required this.receipts,
    required this.averageReceipt,
    required this.throughTavern,
    required this.onlyInTill,
    required this.empty,
    required this.explanation,
    required this.notConnected,
    required this.notRead,
    required this.incomplete,
    required this.tooOld,
    required this.upToDate,
    required this.neverRead,
    required this.lastRead,
    required this.failed,
    required this.problems,
  });

  final String fromTavern;
  final String fromTill;
  final String receipts;
  final String averageReceipt;
  final String throughTavern;
  final String onlyInTill;
  final String empty;
  final String explanation;
  final String notConnected;

  /// Stands before the days.
  final String notRead;

  /// Stands before the days.
  final String incomplete;

  /// Stands before the days.
  final String tooOld;
  final String upToDate;
  final String neverRead;

  /// Stands before the time.
  final String lastRead;
  final String failed;
  final Map<ServiceProblem, String> problems;

  /// The texts in the language of [StatisticsStrings.of].
  static TillStrings of(BuildContext context) =>
      values.byName(StatisticsStrings.of(context).name);

  /// Names [days], which are in order, such as `Dec 1 – Dec 4, Dec 9`.
  String days(StatisticsStrings strings, List<DateTime> days) {
    final ranges = <(DateTime, DateTime)>[];
    for (final day in days) {
      if (ranges.lastOrNull case (final first, final last)
          when day.difference(last).inDays == 1) {
        ranges.last = (first, day);
      } else {
        ranges.add((day, day));
      }
    }
    return [
      for (final (first, last) in ranges)
        if (first == last)
          strings.date(first)
        else
          '${strings.date(first)} – ${strings.date(last)}',
    ].join(', ');
  }

  /// Names a moment on this device, such as `Dec 28, 4:05`.
  String time(StatisticsStrings strings, DateTime time) {
    final local = time.toLocal();
    final minute = '${local.minute}'.padLeft(2, '0');
    return '${strings.date(local)}, ${local.hour}:$minute';
  }
}

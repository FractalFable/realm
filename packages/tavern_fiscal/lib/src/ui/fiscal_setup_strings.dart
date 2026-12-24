import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'fiscal_strings.dart';

/// The texts for setting the till up. They move to `realm_l10n` once that
/// exists.
enum FiscalSetupStrings {
  en(
    title: 'Till',
    intro:
        'When a bill is paid, Tavern can send it to your till, which makes the '
        'fiscal receipt and prints it.',
    noKey:
        'The till does not accept the key, or there is none yet. Add it under '
        'API keys, then come back.',
    noTill: 'The till cannot be reached, so there is nothing to choose from.',
    reload: 'Ask the till again',
    isOn: 'Send paid bills to the till',
    isOnHelp: 'Only bills that are paid while this is on.',
    needsMethods: 'Choose what the till calls cash and card first.',
    cash: 'Cash',
    card: 'Card',
    online: 'Paid online',
    notChosen: 'Not chosen',
    onlineIsCash:
        'Online payments are cash in the till, so the drawer will not match.',
    onlineHelp:
        'Only needed if guests can pay online. Ask your accountant which one '
        'it is. Without it, bills that are paid online wait for staff.',
    articles: 'Articles',
    articlesHelp:
        'Each item on the menu needs an article in the till, which decides its '
        'tax. A bill with an item that has none waits until you choose one.',
    match: 'Match by name',
    noArticle: 'No article',
    gone: 'Not in the till any more',
    choose: 'Choose an article',
    search: 'Search',
    none: 'None',
    save: 'Save',
    changed:
        'Another admin has changed this meanwhile. Here is how it is now, '
        'so make your changes again.',
    uncertain: 'We do not know whether this was saved. Save again.',
    sameMethod:
        'Cash and card are the same in the till, so the tax office cannot '
        'tell them apart.',
    saved: 'Saved',
    turnOnTitle: 'Send real sales from now on?',
    turnOnText:
        'Every bill that is paid from now on goes to the till and to the tax '
        'office. There is no test mode, and a receipt can only be cancelled '
        'in the till. Look at the first receipt together with the till.',
    turnOn: 'Turn on and save',
    cancel: 'Cancel',
  ),
  sl(
    title: 'Blagajna',
    intro:
        'Ko je račun plačan, ga lahko Tavern pošlje v vašo blagajno, ki izda '
        'in natisne davčni račun.',
    noKey:
        'Blagajna ne sprejme ključa ali pa ga še ni. Dodajte ga pod ključi '
        'API in se vrnite sem.',
    noTill: 'Blagajna ni dosegljiva, zato ni česa izbrati.',
    reload: 'Vprašaj blagajno znova',
    isOn: 'Pošiljaj plačane račune v blagajno',
    isOnHelp: 'Samo račune, ki so plačani, ko je to vklopljeno.',
    needsMethods: 'Najprej izberite, kaj sta v blagajni gotovina in kartica.',
    cash: 'Gotovina',
    card: 'Kartica',
    online: 'Plačano na spletu',
    notChosen: 'Ni izbrano',
    onlineIsCash:
        'Spletna plačila so v blagajni gotovina, zato se predal ne bo ujemal.',
    onlineHelp:
        'Potrebno samo, če lahko gostje plačajo na spletu. Kaj izbrati, '
        'vprašajte računovodstvo. Brez tega računi, plačani na spletu, čakajo '
        'na osebje.',
    articles: 'Artikli',
    articlesHelp:
        'Vsaka postavka menija potrebuje artikel v blagajni, ki določa njen '
        'davek. Račun s postavko brez artikla čaka, dokler ga ne izberete.',
    match: 'Poveži po imenu',
    noArticle: 'Brez artikla',
    gone: 'Ni več v blagajni',
    choose: 'Izberite artikel',
    search: 'Išči',
    none: 'Brez',
    save: 'Shrani',
    changed:
        'Drug skrbnik je to medtem spremenil. Tukaj je zdaj veljavno '
        'stanje, zato svoje spremembe ponovite.',
    uncertain: 'Ne vemo, ali je to shranjeno. Shranite še enkrat.',
    sameMethod:
        'Gotovina in kartica sta v blagajni isto, zato ju davčna uprava ne '
        'more ločiti.',
    saved: 'Shranjeno',
    turnOnTitle: 'Od zdaj naprej pošiljati prave prodaje?',
    turnOnText:
        'Vsak račun, ki je plačan od zdaj naprej, gre v blagajno in na '
        'davčno upravo. Preizkusnega načina ni, račun pa je mogoče samo '
        'stornirati v blagajni. Prvi račun preverite skupaj z blagajno.',
    turnOn: 'Vklopi in shrani',
    cancel: 'Prekliči',
  );

  const FiscalSetupStrings({
    required this.title,
    required this.intro,
    required this.noKey,
    required this.noTill,
    required this.reload,
    required this.isOn,
    required this.isOnHelp,
    required this.needsMethods,
    required this.cash,
    required this.card,
    required this.online,
    required this.notChosen,
    required this.onlineIsCash,
    required this.onlineHelp,
    required this.articles,
    required this.articlesHelp,
    required this.match,
    required this.noArticle,
    required this.gone,
    required this.choose,
    required this.search,
    required this.none,
    required this.save,
    required this.changed,
    required this.uncertain,
    required this.sameMethod,
    required this.saved,
    required this.turnOnTitle,
    required this.turnOnText,
    required this.turnOn,
    required this.cancel,
  });

  final String title;
  final String intro;
  final String noKey;
  final String noTill;
  final String reload;
  final String isOn;
  final String isOnHelp;
  final String needsMethods;
  final String cash;
  final String card;
  final String online;
  final String notChosen;
  final String onlineIsCash;
  final String onlineHelp;
  final String articles;
  final String articlesHelp;
  final String match;
  final String noArticle;
  final String gone;
  final String choose;
  final String search;
  final String none;
  final String save;
  final String changed;
  final String uncertain;
  final String sameMethod;
  final String saved;
  final String turnOnTitle;
  final String turnOnText;
  final String turnOn;
  final String cancel;

  /// The texts in the language of the device, or in English.
  static FiscalSetupStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// The last [day] with sales that was read from the till.
  String lastSalesDay(DateTime day) => switch (this) {
    en =>
      'Last day with sales read from the till: '
          '${const DefaultMaterialLocalizations().formatShortDate(day)}.',
    sl =>
      'Zadnji dan s prodajo, prebran iz blagajne: '
          '${day.day}. ${day.month}. ${day.year}.',
  };

  /// How many items got an article.
  String matched(int count) => switch (this) {
    en => 'Found $count. Check them before you save.',
    sl => 'Najdenih: $count. Preverite jih, preden shranite.',
  };

  /// How many items have no article yet.
  String missing(int count) => switch (this) {
    en => 'Items without an article: $count',
    sl => 'Postavke brez artikla: $count',
  };

  /// What to tell an admin about [error].
  String explain(BuildContext context, ApiError error) =>
      switch (error.fieldErrors) {
        {'key': _} => noKey,
        {'settings': _} => changed,
        _ => FiscalStrings.of(context).explain(error),
      };
}

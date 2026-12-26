import 'dart:math';

import 'package:intl/intl.dart';
import 'package:tavern_core/tavern_core.dart';

/// The texts of the guest menu in every [GuestLanguage]. They move to
/// `realm_l10n` once that package exists.
enum MenuLanguage {
  en(
    language: 'Language',
    avoid: 'Hide items with',
    contains: 'Contains',
    soldOut: 'Sold out',
    empty: 'The menu is empty right now.',
    allHidden: 'Everything on the menu contains something you chose to hide.',
    failed: 'We could not load the menu.',
    retry: 'Try again',
    loading: 'Loading the menu',
    askStaff: 'Allergies? Please also tell our staff.',
  ),
  sl(
    language: 'Jezik',
    avoid: 'Skrij izdelke, ki vsebujejo',
    contains: 'Vsebuje',
    soldOut: 'Razprodano',
    empty: 'Meni je trenutno prazen.',
    allHidden: 'Vse na meniju vsebuje nekaj, kar želite skriti.',
    failed: 'Menija ni bilo mogoče naložiti.',
    retry: 'Poskusi znova',
    loading: 'Nalaganje menija',
    askStaff: 'Imate alergijo? Povejte tudi osebju.',
  ),
  de(
    language: 'Sprache',
    avoid: 'Ausblenden, was Folgendes enthält',
    contains: 'Enthält',
    soldOut: 'Ausverkauft',
    empty: 'Die Karte ist gerade leer.',
    allHidden: 'Alles auf der Karte enthält etwas, das Sie ausblenden.',
    failed: 'Wir konnten die Karte nicht laden.',
    retry: 'Noch einmal versuchen',
    loading: 'Karte wird geladen',
    askStaff: 'Allergien? Bitte sagen Sie es auch unserem Personal.',
  ),
  it(
    language: 'Lingua',
    avoid: 'Nascondi i prodotti con',
    contains: 'Contiene',
    soldOut: 'Esaurito',
    empty: 'Al momento il menù è vuoto.',
    allHidden:
        'Tutto quello che c’è nel menù contiene qualcosa che hai scelto di '
        'nascondere.',
    failed: 'Non siamo riusciti a caricare il menù.',
    retry: 'Riprova',
    loading: 'Caricamento del menù',
    askStaff: 'Allergie? Dillo anche al nostro personale.',
  ),
  hr(
    language: 'Jezik',
    avoid: 'Sakrij stavke koje sadrže',
    contains: 'Sadrži',
    soldOut: 'Rasprodano',
    empty: 'Jelovnik je trenutačno prazan.',
    allHidden: 'Sve na jelovniku sadrži nešto što ste odlučili sakriti.',
    failed: 'Jelovnik nije bilo moguće učitati.',
    retry: 'Pokušaj ponovno',
    loading: 'Učitavanje jelovnika',
    askStaff: 'Imate alergiju? Recite to i osoblju.',
  );

  const MenuLanguage({
    required this.language,
    required this.avoid,
    required this.contains,
    required this.soldOut,
    required this.empty,
    required this.allHidden,
    required this.failed,
    required this.retry,
    required this.loading,
    required this.askStaff,
  });

  /// Read aloud before the name of the language.
  final String language;

  /// Title of the allergen filter.
  final String avoid;

  /// Label before an item's allergens.
  final String contains;

  /// Shown in place of the price.
  final String soldOut;

  /// Shown when the venue has no menu.
  final String empty;

  /// Shown when the filter hides every item.
  final String allHidden;

  /// Shown when loading fails.
  final String failed;

  /// Label of the retry button.
  final String retry;

  /// Read aloud while loading.
  final String loading;

  /// Reminder that is on every menu.
  final String askStaff;

  /// The language for a browser's [languageCode], or English.
  static MenuLanguage fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;

  /// Read aloud for the crossed-out regular [price].
  String insteadOf(Money price) => switch (this) {
    en => 'instead of ${this.price(price)}',
    sl => 'namesto ${this.price(price)}',
    de => 'statt ${this.price(price)}',
    it => 'invece di ${this.price(price)}',
    hr => 'umjesto ${this.price(price)}',
  };

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

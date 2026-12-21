import 'dart:math';

import 'package:intl/intl.dart';
import 'package:tavern_core/tavern_core.dart';

/// Languages the guest menu is available in. Its texts move to `realm_l10n`
/// once that package exists.
enum MenuLanguage {
  en(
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
    avoid: 'Skrij izdelke, ki vsebujejo',
    contains: 'Vsebuje',
    soldOut: 'Razprodano',
    empty: 'Meni je trenutno prazen.',
    allHidden: 'Vse na meniju vsebuje nekaj, kar želite skriti.',
    failed: 'Menija ni bilo mogoče naložiti.',
    retry: 'Poskusi znova',
    loading: 'Nalaganje menija',
    askStaff: 'Imate alergijo? Povejte tudi osebju.',
  );

  const MenuLanguage({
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

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}

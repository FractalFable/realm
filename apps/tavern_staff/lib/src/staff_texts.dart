import 'package:flutter/widgets.dart';

/// The languages of the staff app, the default one first.
const staffLocales = [Locale('en'), Locale('sl')];

/// The texts of the frame around the sections, which have their own.
extension StaffTexts on BuildContext {
  /// [english] in the language of the app. Add new texts to [slovenianTexts].
  String staffText(String english) =>
      staffTextIn(Localizations.localeOf(this), english);
}

/// [english] in the language of [locale], for where the app is not there yet.
String staffTextIn(Locale locale, String english) =>
    locale.languageCode == 'sl' ? slovenianTexts[english] ?? english : english;

/// The language of the texts: the browser's first one, or else English.
Locale staffLocale(BuildContext context) => staffLocales.firstWhere(
  (locale) =>
      locale.languageCode ==
      View.of(context).platformDispatcher.locale.languageCode,
  orElse: () => staffLocales.first,
);

/// What each English text is in Slovenian.
const slovenianTexts = {
  'Orders': 'Naročila',
  'Floor': 'Prostor',
  'Bills': 'Računi',
  'Menu': 'Meni',
  'Shifts': 'Izmene',
  'Checklists': 'Opravila',
  'Recipes': 'Recepti',
  'Cash up': 'Zaključek',
  'Stock': 'Zaloga',
  'Reservations': 'Rezervacije',
  'Songs': 'Glasba',
  'Assistant': 'Pomočnik',
  'Quiz': 'Kviz',
  'Settings': 'Nastavitve',
  'Tables': 'Mize',
  'Staff': 'Osebje',
  'Statistics': 'Statistika',
  'Activity': 'Dejavnost',
  'Events': 'Dogodki',
  'Receipts': 'Davčni računi',
  'More': 'Več',
  'Bar display': 'Zaslon za šank',
  'Kitchen display': 'Zaslon za kuhinjo',
  'Fiscal receipts that need you': 'Davčni računi, ki čakajo na vas',
  'Features': 'Funkcije',
  'Ordering, takeaway, events, quiz and more':
      'Naročanje, prevzem, dogodki, kviz in drugo',
  'Branding': 'Podoba lokala',
  'Name, colors and logo of the venue': 'Ime, barve in logotip lokala',
  'Opening hours': 'Delovni čas',
  'Normal week, holidays and other special days':
      'Običajen teden, prazniki in drugi posebni dnevi',
  'API keys': 'Ključi API',
  'For payments, AI and other services':
      'Za plačila, umetno inteligenco in druge storitve',
  'Till': 'Blagajna',
  'Fiscal receipts for paid bills': 'Davčni računi za plačane račune',
  'Server health': 'Stanje strežnika',
  'Database, backups and outside services':
      'Baza, varnostne kopije in zunanje storitve',
};

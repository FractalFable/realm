import 'package:flutter/widgets.dart';

/// The few words that the components of Realm say by themselves, mostly to
/// screen readers, in the languages of the apps. Other languages get English.
@immutable
class RealmLabels {
  const RealmLabels._({
    required this.back,
    required this.close,
    required this.dismiss,
    required this.dialog,
    required this.cancel,
    required this.choose,
    required this.previousMonth,
    required this.nextMonth,
    required this.cut,
    required this.copy,
    required this.paste,
    required this.selectAll,
    required this.months,
    required this.weekdays,
  });

  static const _english = RealmLabels._(
    back: 'Back',
    close: 'Close',
    dismiss: 'Dismiss',
    dialog: 'Dialog',
    cancel: 'Cancel',
    choose: 'Choose',
    previousMonth: 'Previous month',
    nextMonth: 'Next month',
    cut: 'Cut',
    copy: 'Copy',
    paste: 'Paste',
    selectAll: 'Select all',
    months:
        'January February March April May June July August September '
        'October November December',
    weekdays: 'Mon Tue Wed Thu Fri Sat Sun',
  );

  static const _byLanguage = {
    'sl': RealmLabels._(
      back: 'Nazaj',
      close: 'Zapri',
      dismiss: 'Opusti',
      dialog: 'Pogovorno okno',
      cancel: 'Prekliči',
      choose: 'Izberi',
      previousMonth: 'Prejšnji mesec',
      nextMonth: 'Naslednji mesec',
      cut: 'Izreži',
      copy: 'Kopiraj',
      paste: 'Prilepi',
      selectAll: 'Izberi vse',
      months:
          'januar februar marec april maj junij julij avgust september '
          'oktober november december',
      weekdays: 'pon tor sre čet pet sob ned',
    ),
    'de': RealmLabels._(
      back: 'Zurück',
      close: 'Schließen',
      dismiss: 'Schließen',
      dialog: 'Dialogfeld',
      cancel: 'Abbrechen',
      choose: 'Auswählen',
      previousMonth: 'Vorheriger Monat',
      nextMonth: 'Nächster Monat',
      cut: 'Ausschneiden',
      copy: 'Kopieren',
      paste: 'Einsetzen',
      selectAll: 'Alle auswählen',
      months:
          'Januar Februar März April Mai Juni Juli August September '
          'Oktober November Dezember',
      weekdays: 'Mo Di Mi Do Fr Sa So',
    ),
    'it': RealmLabels._(
      back: 'Indietro',
      close: 'Chiudi',
      dismiss: 'Ignora',
      dialog: 'Finestra di dialogo',
      cancel: 'Annulla',
      choose: 'Scegli',
      previousMonth: 'Mese precedente',
      nextMonth: 'Mese successivo',
      cut: 'Taglia',
      copy: 'Copia',
      paste: 'Incolla',
      selectAll: 'Seleziona tutto',
      months:
          'gennaio febbraio marzo aprile maggio giugno luglio agosto '
          'settembre ottobre novembre dicembre',
      weekdays: 'lun mar mer gio ven sab dom',
    ),
    'hr': RealmLabels._(
      back: 'Natrag',
      close: 'Zatvori',
      dismiss: 'Odbaci',
      dialog: 'Dijalog',
      cancel: 'Odustani',
      choose: 'Odaberi',
      previousMonth: 'Prethodni mjesec',
      nextMonth: 'Sljedeći mjesec',
      cut: 'Izreži',
      copy: 'Kopiraj',
      paste: 'Zalijepi',
      selectAll: 'Odaberi sve',
      months:
          'siječanj veljača ožujak travanj svibanj lipanj srpanj kolovoz '
          'rujan listopad studeni prosinac',
      weekdays: 'pon uto sri čet pet sub ned',
    ),
  };

  /// The words in the language of the app around [context].
  static RealmLabels of(BuildContext context) =>
      _byLanguage[Localizations.maybeLocaleOf(context)?.languageCode] ??
      _english;

  /// Goes to the page before.
  final String back;

  /// Closes a page or a dialog.
  final String close;

  /// What a tap next to a dialog does.
  final String dismiss;

  /// What a screen reader calls a dialog without a title.
  final String dialog;

  /// Leaves everything as it is.
  final String cancel;

  /// Takes what is chosen.
  final String choose;

  /// Turns the calendar back.
  final String previousMonth;

  /// Turns the calendar forward.
  final String nextMonth;

  /// Moves the text to the clipboard.
  final String cut;

  /// Copies the text to the clipboard.
  final String copy;

  /// Inserts the text from the clipboard.
  final String paste;

  /// Selects the whole text.
  final String selectAll;

  /// The names of the months, with a space between them.
  final String months;

  /// The short names of the days from Monday, with a space between them.
  final String weekdays;

  /// Such as "December 2026".
  String month(DateTime day) =>
      '${months.split(' ')[day.month - 1]} ${day.year}';
}

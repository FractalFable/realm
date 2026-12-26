import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum HoursAdminStrings {
  en(
    title: 'Opening hours',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    week: 'Normal week',
    noWeek: 'There are no hours yet, so guests do not see any. Tap a day to add them. Days that you leave out then count as closed.',
    closed: 'Closed',
    allDay: '24 hours',
    specialDays: 'Special days',
    specialHint: 'Holidays and other days when the hours are different.',
    noSpecialDays: 'None are coming up.',
    addSpecialDay: 'Add special day',
    editSpecialDay: 'Change special day',
    firstDay: 'First day',
    lastDay: 'Last day',
    isOpen: 'Open',
    opens: 'From',
    closes: 'To',
    addPeriod: 'Add hours',
    removePeriod: 'Remove these hours',
    nextDay: 'Closes the next day.',
    sameHours: 'Same hours on',
    save: 'Save',
    cancel: 'Cancel',
    delete: 'Delete',
    deleteText: 'The hours of the normal week apply again.',
    invalidTime: 'Such as 16:00',
    invalidNote: 'Use one line of up to $maxMenuNameLength characters.',
    tooManyDays: 'Choose at most $maxSpecialDaysAtOnce days at once.',
    overlap: 'Some of these hours overlap. Look at the night before and the day after too.',
    taken:
        'One of these days is already a special day. Change that one instead.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
    weekdays: [
      ...['Monday', 'Tuesday', 'Wednesday', 'Thursday'],
      ...['Friday', 'Saturday', 'Sunday'],
    ],
  ),
  sl(
    title: 'Delovni čas',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    week: 'Običajen teden',
    noWeek: 'Delovnega časa še ni, zato ga gostje ne vidijo. Tapnite dan, da ga dodate. Dnevi, ki jih izpustite, potem veljajo za zaprte.',
    closed: 'Zaprto',
    allDay: '24 ur',
    specialDays: 'Posebni dnevi',
    specialHint: 'Prazniki in drugi dnevi z drugačnim delovnim časom.',
    noSpecialDays: 'V prihodnje jih ni.',
    addSpecialDay: 'Dodaj posebni dan',
    editSpecialDay: 'Spremeni posebni dan',
    firstDay: 'Prvi dan',
    lastDay: 'Zadnji dan',
    isOpen: 'Odprto',
    opens: 'Od',
    closes: 'Do',
    addPeriod: 'Dodaj ure',
    removePeriod: 'Odstrani te ure',
    nextDay: 'Zapre se naslednji dan.',
    sameHours: 'Enako velja za',
    save: 'Shrani',
    cancel: 'Prekliči',
    delete: 'Izbriši',
    deleteText: 'Spet bo veljal običajni delovni čas.',
    invalidTime: 'Na primer 16:00',
    invalidNote: 'Vnesite eno vrstico z največ $maxMenuNameLength znaki.',
    tooManyDays: 'Izberite največ $maxSpecialDaysAtOnce dni naenkrat.',
    overlap:
        'Nekatere ure se prekrivajo. Preverite tudi noč prej in dan pozneje.',
    taken: 'Eden od teh dni je že posebni dan. Spremenite tistega.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    weekdays: [
      ...['Ponedeljek', 'Torek', 'Sreda', 'Četrtek'],
      ...['Petek', 'Sobota', 'Nedelja'],
    ],
  );

  const HoursAdminStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.week,
    required this.noWeek,
    required this.closed,
    required this.allDay,
    required this.specialDays,
    required this.specialHint,
    required this.noSpecialDays,
    required this.addSpecialDay,
    required this.editSpecialDay,
    required this.firstDay,
    required this.lastDay,
    required this.isOpen,
    required this.opens,
    required this.closes,
    required this.addPeriod,
    required this.removePeriod,
    required this.nextDay,
    required this.sameHours,
    required this.save,
    required this.cancel,
    required this.delete,
    required this.deleteText,
    required this.invalidTime,
    required this.invalidNote,
    required this.tooManyDays,
    required this.overlap,
    required this.taken,
    required this.unreachable,
    required this.failed,
    required this.weekdays,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String week;
  final String noWeek;
  final String closed;
  final String allDay;
  final String specialDays;
  final String specialHint;
  final String noSpecialDays;
  final String addSpecialDay;
  final String editSpecialDay;
  final String firstDay;
  final String lastDay;
  final String isOpen;
  final String opens;
  final String closes;
  final String addPeriod;
  final String removePeriod;
  final String nextDay;
  final String sameHours;
  final String save;
  final String cancel;
  final String delete;
  final String deleteText;
  final String invalidTime;
  final String invalidNote;
  final String tooManyDays;
  final String overlap;
  final String taken;
  final String unreachable;
  final String failed;

  /// From Monday.
  final List<String> weekdays;

  /// The texts in the language of the device, or in English.
  static HoursAdminStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// The name of [day].
  String weekday(Weekday day) => weekdays[day.index];

  /// Label of the reason in [language].
  String noteIn(GuestLanguage language) {
    final within = LanguageStrings.values.byName(name).within(language);
    return switch (this) {
      en => 'Reason $within (optional)',
      sl => 'Razlog $within (neobvezno)',
    };
  }

  /// Writes [date], such as `Friday, Dec 25, 2026`.
  String date(DateTime date) => '${weekday(Weekday.of(date))}, ${_date(date)}';

  /// Writes the days from [first] to [last].
  String days(DateTime first, DateTime last) =>
      first == last ? date(first) : '${_date(first)} – ${_date(last)}';

  String _date(DateTime date) => switch (this) {
    en => const DefaultMaterialLocalizations().formatShortDate(date),
    sl => '${date.day}. ${date.month}. ${date.year}',
  };

  /// Writes [periods] of one day, such as `10:00–14:00, 17:00–02:00`.
  String periods(List<OpeningPeriod> periods) => periods.isEmpty
      ? closed
      : [
          for (final period in periods)
            if (period.length == OpeningPeriod.minutesPerDay)
              allDay
            else
              '${period.opens}–${period.closes}',
        ].join(', ');

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when error.fieldErrors.containsKey('periods') => overlap,
    .conflict => taken,
    _ => failed,
  };
}

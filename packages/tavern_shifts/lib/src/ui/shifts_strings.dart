import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum ShiftsStrings {
  en(
    title: 'Shifts',
    loading: 'Loading',
    retry: 'Try again',
    refresh: 'Refresh',
    previous: 'Previous week',
    next: 'Next week',
    thisWeek: 'This week',
    today: 'Today',
    nobody: 'Nobody',
    noName: 'Admin without a name',
    you: 'you',
    nextDay: 'ends the next day',
    hoursPerPerson: 'Hours this week',
    actions: 'Change',
    add: 'Add shift',
    edit: 'Edit',
    delete: 'Delete',
    types: 'Kinds of shift',
    typesHint: 'They fill in the form for a new shift. Changing one leaves the shifts that are planned already as they are.',
    addType: 'Add kind',
    noTypes: 'There are none yet. Add the ones you use often, such as Morning or Evening.',
    person: 'Who',
    day: 'Day',
    name: 'Name, such as Evening',
    optionalName: 'Name (optional)',
    starts: 'From',
    ends: 'To',
    save: 'Save',
    cancel: 'Cancel',
    close: 'Close',
    invalidName: 'Enter up to $maxShiftNameLength characters.',
    invalidTime: 'Such as 16:00',
    noPerson: 'Pick someone.',
    overlap: 'This person already works at that time.',
    taken: 'There is already a kind of shift with this name.',
    left: 'This person no longer works here.',
    gone: 'Someone else has deleted this. Look at the week again.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
    weekdays: [
      ...['Monday', 'Tuesday', 'Wednesday', 'Thursday'],
      ...['Friday', 'Saturday', 'Sunday'],
    ],
  ),
  sl(
    title: 'Izmene',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    refresh: 'Osveži',
    previous: 'Prejšnji teden',
    next: 'Naslednji teden',
    thisWeek: 'Ta teden',
    today: 'Danes',
    nobody: 'Nihče',
    noName: 'Skrbnik brez imena',
    you: 'vi',
    nextDay: 'konča se naslednji dan',
    hoursPerPerson: 'Ure ta teden',
    actions: 'Spremeni',
    add: 'Dodaj izmeno',
    edit: 'Uredi',
    delete: 'Izbriši',
    types: 'Vrste izmen',
    typesHint: 'Izpolnijo obrazec za novo izmeno. Če vrsto spremenite, že načrtovane izmene ostanejo, kakršne so.',
    addType: 'Dodaj vrsto',
    noTypes: 'Vrst še ni. Dodajte tiste, ki jih pogosto uporabljate, na primer Jutranja ali Večerna.',
    person: 'Kdo',
    day: 'Dan',
    name: 'Ime, na primer Večerna',
    optionalName: 'Ime (neobvezno)',
    starts: 'Od',
    ends: 'Do',
    save: 'Shrani',
    cancel: 'Prekliči',
    close: 'Zapri',
    invalidName: 'Vnesite največ $maxShiftNameLength znakov.',
    invalidTime: 'Na primer 16:00',
    noPerson: 'Izberite osebo.',
    overlap: 'Ta oseba takrat že dela.',
    taken: 'Vrsta izmene s tem imenom že obstaja.',
    left: 'Ta oseba ne dela več tukaj.',
    gone: 'To je nekdo že izbrisal. Znova poglejte teden.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    weekdays: [
      ...['Ponedeljek', 'Torek', 'Sreda', 'Četrtek'],
      ...['Petek', 'Sobota', 'Nedelja'],
    ],
  );

  const ShiftsStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.refresh,
    required this.previous,
    required this.next,
    required this.thisWeek,
    required this.today,
    required this.nobody,
    required this.noName,
    required this.you,
    required this.nextDay,
    required this.hoursPerPerson,
    required this.actions,
    required this.add,
    required this.edit,
    required this.delete,
    required this.types,
    required this.typesHint,
    required this.addType,
    required this.noTypes,
    required this.person,
    required this.day,
    required this.name,
    required this.optionalName,
    required this.starts,
    required this.ends,
    required this.save,
    required this.cancel,
    required this.close,
    required this.invalidName,
    required this.invalidTime,
    required this.noPerson,
    required this.overlap,
    required this.taken,
    required this.left,
    required this.gone,
    required this.unreachable,
    required this.failed,
    required this.weekdays,
  });

  final String title;
  final String loading;
  final String retry;
  final String refresh;
  final String previous;
  final String next;
  final String thisWeek;
  final String today;
  final String nobody;
  final String noName;
  final String you;
  final String nextDay;
  final String hoursPerPerson;
  final String actions;
  final String add;
  final String edit;
  final String delete;
  final String types;
  final String typesHint;
  final String addType;
  final String noTypes;
  final String person;
  final String day;
  final String name;
  final String optionalName;
  final String starts;
  final String ends;
  final String save;
  final String cancel;
  final String close;
  final String invalidName;
  final String invalidTime;
  final String noPerson;
  final String overlap;
  final String taken;
  final String left;
  final String gone;
  final String unreachable;
  final String failed;

  /// From Monday.
  final List<String> weekdays;

  /// The texts in the language of the device, or in English.
  static ShiftsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Names a day, such as `Monday, Dec 28`.
  String dayName(DateTime day) =>
      '${weekdays[Weekday.of(day).index]}, ${_date(day)}';

  /// Names the week from [monday], such as `Dec 28 – Jan 3, 2027`.
  String week(DateTime monday) {
    final sunday = monday.add(const Duration(days: 6));
    return switch (this) {
      en => '${_date(monday)} – ${_date(sunday)}, ${sunday.year}',
      sl => '${_date(monday)} – ${_date(sunday)} ${sunday.year}',
    };
  }

  String _date(DateTime day) => switch (this) {
    en => const DefaultMaterialLocalizations().formatShortMonthDay(day),
    sl => '${day.day}. ${day.month}.',
  };

  /// What to call [person].
  String personName(ShiftPersonDto? person, {bool isOwn = false}) {
    final name = person?.displayName ?? noName;
    return isOwn ? '$name ($you)' : name;
  }

  /// Writes [hours], such as `16:00–00:00`.
  String hours(OpeningPeriod hours) => '${hours.opens}–${hours.closes}';

  /// Writes a length, such as `7 h 30 min`.
  String length(int minutes) => [
    if (minutes >= 60) '${minutes ~/ 60} h',
    if (minutes % 60 != 0) '${minutes % 60} min',
  ].join(' ');

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when error.fieldErrors.containsKey('hours') => overlap,
    .conflict => taken,
    .notFound when error.fieldErrors.containsKey('accountId') => left,
    .notFound => gone,
    _ => failed,
  };
}

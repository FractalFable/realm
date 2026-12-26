import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'menu_admin_strings.dart';

/// The texts about happy hours. They move to `realm_l10n` once that package
/// exists.
enum HappyHourStrings {
  en(
    title: 'Happy hour',
    hint: 'Things cost less at these hours, and go back to their price by themselves. Choices and extras cost the same as always.',
    isOff: 'This does not count yet. Turn on Happy hour under Features in the settings, with the time zone of your venue.',
    add: 'Add hours',
    edit: 'Edit',
    deleteQuestion: 'Things cost the same as always then. Orders that you have keep their prices.',
    onDays: 'Starts on',
    noDays: 'Choose at least one day.',
    starts: 'From',
    ends: 'Until',
    invalidTime: 'Enter a time such as 17:00.',
    nextDay: 'It ends on the next day.',
    percentOff: 'How much less, in percent',
    invalidPercent: 'Enter a whole number from 1 to 100.',
    what: 'What costs less',
    wholeMenu: 'The whole menu',
    nothing: 'Choose what costs less.',
    goneCategory: 'a category that is gone',
    tooMany:
        'You have $maxHappyHours of these already, and more do not fit. Change or delete one.',
    days: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  ),
  sl(
    title: 'Srečne urice',
    hint: 'Ob teh urah so stvari cenejše, potem pa se cene same vrnejo. Izbire in dodatki stanejo enako kot vedno.',
    isOff: 'To še ne velja. V nastavitvah pod Funkcije vklopite Srečne urice in vnesite časovni pas lokala.',
    add: 'Dodaj ure',
    edit: 'Uredi',
    deleteQuestion: 'Stvari bodo potem stale enako kot vedno. Naročila, ki jih že imate, obdržijo svoje cene.',
    onDays: 'Začne se',
    noDays: 'Izberite vsaj en dan.',
    starts: 'Od',
    ends: 'Do',
    invalidTime: 'Vnesite uro, na primer 17:00.',
    nextDay: 'Konča se naslednji dan.',
    percentOff: 'Koliko manj, v odstotkih',
    invalidPercent: 'Vnesite celo število od 1 do 100.',
    what: 'Kaj je ceneje',
    wholeMenu: 'Celoten meni',
    nothing: 'Izberite, kaj je ceneje.',
    goneCategory: 'kategorija, ki je ni več',
    tooMany:
        'Teh imate že $maxHappyHours in več jih ni mogoče dodati. Spremenite ali izbrišite katero.',
    days: ['pon.', 'tor.', 'sre.', 'čet.', 'pet.', 'sob.', 'ned.'],
  );

  const HappyHourStrings({
    required this.title,
    required this.hint,
    required this.isOff,
    required this.add,
    required this.edit,
    required this.deleteQuestion,
    required this.onDays,
    required this.noDays,
    required this.starts,
    required this.ends,
    required this.invalidTime,
    required this.nextDay,
    required this.percentOff,
    required this.invalidPercent,
    required this.what,
    required this.wholeMenu,
    required this.nothing,
    required this.goneCategory,
    required this.tooMany,
    required this.days,
  });

  final String title;
  final String hint;
  final String isOff;
  final String add;
  final String edit;
  final String deleteQuestion;
  final String onDays;
  final String noDays;
  final String starts;
  final String ends;
  final String invalidTime;
  final String nextDay;
  final String percentOff;
  final String invalidPercent;
  final String what;
  final String wholeMenu;
  final String nothing;
  final String goneCategory;
  final String tooMany;

  /// Short names, from Monday.
  final List<String> days;

  /// The texts in the language of the rest of the menu.
  static HappyHourStrings of(BuildContext context) =>
      values.byName(MenuAdminStrings.of(context).name);

  /// Such as `Mon, Fri 17:00–19:00`.
  String when(HappyHourDto happyHour) =>
      '${[for (final day in happyHour.days) days[day.index]].join(', ')} '
      '${happyHour.hours.opens}–${happyHour.hours.closes}';

  /// Such as `−20 % · Drinks`.
  String whatOff(HappyHourDto happyHour, MenuDto menu) {
    final ids = happyHour.categoryIds;
    final names = [
      for (final category in menu.categories)
        if (ids?.contains(category.id) ?? false) category.name.resolve(name),
    ];
    return [
      '−${happyHour.percentOff} %',
      if (ids == null)
        wholeMenu
      else if (names.isEmpty)
        goneCategory
      else
        names.join(', '),
    ].join(' · ');
  }

  /// What to tell the admin about [error].
  String? explain(ApiError error) =>
      error.fieldErrors.containsKey('happyHours') ? tooMany : null;
}

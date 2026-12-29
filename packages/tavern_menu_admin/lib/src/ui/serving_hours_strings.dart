import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'happy_hour_strings.dart';
import 'menu_admin_strings.dart';

/// The texts about when guests can order from a category. They move to
/// `realm_l10n` once that package exists.
enum ServingHoursStrings {
  en(
    title: 'When guests can order',
    always: 'All the time, as long as you take orders.',
    hint: 'At other times, guests still see what is in it, but cannot order it. Staff can always order it.',
    add: 'Add hours',
    remove: 'Remove these hours',
    timeZone: 'Tavern does not know your time zone yet, so it cannot tell when these hours are. Set it under Features in the settings, for example with Happy hour, and then save this again.',
  ),
  sl(
    title: 'Kdaj lahko gostje naročijo',
    always: 'Ves čas, dokler sprejemate naročila.',
    hint: 'Ob drugem času gostje še vedno vidijo, kaj je v njej, naročiti pa ne morejo. Osebje lahko naroči vedno.',
    add: 'Dodaj ure',
    remove: 'Odstrani te ure',
    timeZone: 'Tavern še ne pozna vašega časovnega pasu, zato ne ve, kdaj so te ure. Nastavite ga v nastavitvah pod Funkcije, na primer pri Srečnih uricah, in nato to znova shranite.',
  );

  const ServingHoursStrings({
    required this.title,
    required this.always,
    required this.hint,
    required this.add,
    required this.remove,
    required this.timeZone,
  });

  final String title;
  final String always;
  final String hint;
  final String add;
  final String remove;
  final String timeZone;

  /// The texts in the language of the rest of the menu.
  static ServingHoursStrings of(BuildContext context) =>
      values.byName(MenuAdminStrings.of(context).name);

  /// Such as `Mon–Fri 11:00–15:00`.
  String describe(List<WeeklyHoursDto> hours) {
    final names = HappyHourStrings.values.byName(name).days;
    return [for (final some in hours) some.describe(names)].join('; ');
  }

  /// What to tell the admin about [error].
  String? explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'hours': 'timeZone'}) => timeZone,
    _ => null,
  };
}

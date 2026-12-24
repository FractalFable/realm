import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum EventsAdminStrings {
  en,
  sl;

  /// The texts in the language of the device, or in English.
  static EventsAdminStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  String _pick(String english, String slovenian) => switch (this) {
    .en => english,
    .sl => slovenian,
  };

  String get events => _pick('Events', 'Dogodki');
  String get past => _pick('Past events', 'Pretekli dogodki');
  String get noEvents => _pick(
    'Nothing is planned. Add an event, and guests see it next to the menu.',
    'Nič ni načrtovano. Dodajte dogodek in gostje ga bodo videli ob meniju.',
  );
  String get addEvent => _pick('Add event', 'Dodaj dogodek');
  String get editEvent => _pick('Edit event', 'Uredi dogodek');
  String get loading => _pick('Loading', 'Nalaganje');
  String get retry => _pick('Try again', 'Poskusi znova');
  String get refresh => _pick('Refresh', 'Osveži');
  String get actions => _pick('Change', 'Spremeni');
  String get edit => _pick('Edit', 'Uredi');
  String get delete => _pick('Delete', 'Izbriši');
  String get save => _pick('Save', 'Shrani');
  String get cancel => _pick('Cancel', 'Prekliči');
  String get hidden => _pick('Hidden from guests', 'Skrito gostom');
  String get titleEn => _pick('Title in English', 'Naslov v angleščini');
  String get titleSl => _pick('Title in Slovenian', 'Naslov v slovenščini');
  String get descriptionEn => _pick(
    'Description in English (optional)',
    'Opis v angleščini (neobvezno)',
  );
  String get descriptionSl => _pick(
    'Description in Slovenian (optional)',
    'Opis v slovenščini (neobvezno)',
  );
  String get day => _pick('Date', 'Datum');
  String get starts => _pick('Starts at', 'Začetek');
  String get ends => _pick('Ends at (optional)', 'Konec (neobvezno)');
  String get isPublished => _pick('Guests can see it', 'Gostje to vidijo');
  String get oneTitle => _pick(
    'Enter a title in at least one language.',
    'Vnesite naslov v vsaj enem jeziku.',
  );
  String get invalidTitle => _pick(
    'Enter up to $maxMenuNameLength characters.',
    'Vnesite največ $maxMenuNameLength znakov.',
  );
  String get invalidDescription => _pick(
    'Enter up to $maxMenuDescriptionLength characters.',
    'Vnesite največ $maxMenuDescriptionLength znakov.',
  );
  String get invalidTime =>
      _pick('Enter a time such as 20:00.', 'Vnesite čas, na primer 20:00.');
  String get deleteEventQuestion => _pick(
    'The event and its photo are gone for good after this.',
    'Dogodek in njegova fotografija bosta trajno izbrisana.',
  );

  /// Writes [date] with its weekday.
  String date(DateTime date) => switch (this) {
    .en => const DefaultMaterialLocalizations().formatFullDate(date),
    .sl =>
      '${_days[date.weekday - 1]}, '
          '${date.day}. ${date.month}. ${date.year}',
  };

  static const _days = [
    'ponedeljek',
    'torek',
    'sreda',
    'četrtek',
    'petek',
    'sobota',
    'nedelja',
  ];

  /// Writes when an event is.
  String time(EventTime time) =>
      '${date(time.day)}, ${time.starts}'
      '${time.ends == null ? '' : '–${time.ends}'}';

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => _pick(
      'We could not reach the server. Try again.',
      'Strežnik ni dosegljiv. Poskusite znova.',
    ),
    .conflict => _pick(
      'There is no room for more. Delete something old first.',
      'Za več ni prostora. Najprej izbrišite kaj starega.',
    ),
    .notFound => _pick(
      'Someone else has deleted this.',
      'To je nekdo že izbrisal.',
    ),
    _ => _pick(
      'Something went wrong. Try again.',
      'Nekaj je šlo narobe. Poskusite znova.',
    ),
  };
}

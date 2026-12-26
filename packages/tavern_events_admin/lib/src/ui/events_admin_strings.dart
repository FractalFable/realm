import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_texts/tavern_texts.dart';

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

  /// Label of the title in [language].
  String titleIn(GuestLanguage language) =>
      '${_pick('Title', 'Naslov')} ${_within(language)}';

  /// Label of the description in [language].
  String descriptionIn(GuestLanguage language) =>
      '${_pick('Description', 'Opis')} ${_within(language)} '
      '(${_pick('optional', 'neobvezno')})';

  String _within(GuestLanguage language) =>
      LanguageStrings.values.byName(name).within(language);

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

  String get close => _pick('Close', 'Zapri');
  String get choosePhoto => _pick('Choose a photo', 'Izberi fotografijo');
  String get removePhoto => _pick('Remove the photo', 'Odstrani fotografijo');
  String get back => _pick('Back', 'Nazaj');
  String get galleries => _pick('Photo galleries', 'Galerije');
  String get noGalleries => _pick(
    'There are no photos yet. Add a gallery, such as for last weekend.',
    'Fotografij še ni. Dodajte galerijo, na primer za prejšnji konec tedna.',
  );
  String get noGallery => _pick(
    'This gallery is not here. Go back to see the others.',
    'Te galerije tu ni. Pojdite nazaj, da vidite druge.',
  );
  String get noPhotos => _pick(
    'Guests see this gallery once it has photos.',
    'Gostje bodo galerijo videli, ko bo imela fotografije.',
  );
  String get addGallery => _pick('Add gallery', 'Dodaj galerijo');
  String get editGallery => _pick('Edit gallery', 'Uredi galerijo');
  String get addPhotos => _pick('Add photos', 'Dodaj fotografije');
  String get addingPhotos => _pick('Adding photos', 'Dodajanje fotografij');
  String get deleteGalleryQuestion => _pick(
    'The gallery and all of its photos are gone for good after this.',
    'Galerija in vse njene fotografije bodo trajno izbrisane.',
  );
  String get deletePhotoQuestion => _pick(
    'The photo is gone for good after this.',
    'Fotografija bo trajno izbrisana.',
  );

  /// Names the photo at place [number].
  String photo(int number) => '${_pick('Photo', 'Fotografija')} $number';

  /// Says how many photos there are.
  String photoCount(int count) =>
      _pick(count == 1 ? '1 photo' : '$count photos', 'Fotografij: $count');

  /// Says how many photos are done.
  String progress(int done, int count) =>
      _pick('$done of $count done', 'Končano: $done od $count');

  /// Says how many photos the server has now.
  String added(int added, int count) =>
      _pick('$added of $count added.', 'Dodanih: $added od $count.');

  /// Says that [count] files are no pictures.
  String unreadable(int count) => _pick(
    'This device cannot read ${count == 1 ? 'one file' : '$count files'} as a '
        'photo, so we left ${count == 1 ? 'it' : 'them'} out.',
    'Naprava ne more prebrati vseh datotek kot fotografije. '
        'Izpuščenih: $count.',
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

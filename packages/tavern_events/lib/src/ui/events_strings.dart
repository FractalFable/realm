import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum EventsStrings {
  en,
  sl,
  de,
  it,
  hr;

  /// The texts in the language [code], or in English.
  static EventsStrings fromCode(String code) => values.asNameMap()[code] ?? en;

  String _pick(String en, String sl, String de, String it, String hr) =>
      switch (this) {
        .en => en,
        .sl => sl,
        .de => de,
        .it => it,
        .hr => hr,
      };

  String get events =>
      _pick('Events', 'Dogodki', 'Veranstaltungen', 'Eventi', 'Događanja');
  String get photos =>
      _pick('Photos', 'Fotografije', 'Fotos', 'Foto', 'Fotografije');
  String get eventsAndPhotos => _pick(
    'Events and photos',
    'Dogodki in fotografije',
    'Veranstaltungen und Fotos',
    'Eventi e foto',
    'Događanja i fotografije',
  );
  String get nothing => _pick(
    'There is nothing here at the moment.',
    'Trenutno tu ni ničesar.',
    'Hier gibt es im Moment nichts.',
    'Al momento qui non c’è niente.',
    'Trenutačno ovdje nema ničega.',
  );
  String get back => _pick('Back', 'Nazaj', 'Zurück', 'Indietro', 'Natrag');
  String get close => _pick('Close', 'Zapri', 'Schließen', 'Chiudi', 'Zatvori');
  String get previous => _pick(
    'Previous photo',
    'Prejšnja fotografija',
    'Vorheriges Foto',
    'Foto precedente',
    'Prethodna fotografija',
  );
  String get next => _pick(
    'Next photo',
    'Naslednja fotografija',
    'Nächstes Foto',
    'Foto successiva',
    'Sljedeća fotografija',
  );

  /// Names one of [count] photos of [title].
  String photo(String title, int number, int count) {
    final photo = _pick('photo', 'fotografija', 'Foto', 'foto', 'fotografija');
    return count == 1 ? '$title, $photo' : '$title, $photo $number / $count';
  }

  /// Writes when an event is, for someone who reads it at [now].
  String time(EventTime time, DateTime now) {
    final today = DateTime.utc(now.year, now.month, now.day);
    final day = switch (time.day.difference(today).inDays) {
      0 => _pick('Today', 'Danes', 'Heute', 'Oggi', 'Danas'),
      1 => _pick('Tomorrow', 'Jutri', 'Morgen', 'Domani', 'Sutra'),
      _ => _date(time.day),
    };
    return ['$day, ${time.starts}', ?time.ends].join('–');
  }

  String _date(DateTime day) {
    final (weekdays, months) = switch (this) {
      .en => (
        [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
        ].followedBy(['Friday', 'Saturday', 'Sunday']),
        [
          ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
          ...['August', 'September', 'October', 'November', 'December'],
        ],
      ),
      .sl => (
        [
          'Ponedeljek',
          'Torek',
          'Sreda',
          'Četrtek',
        ].followedBy(['Petek', 'Sobota', 'Nedelja']),
        [
          ...['januar', 'februar', 'marec', 'april', 'maj', 'junij', 'julij'],
          ...['avgust', 'september', 'oktober', 'november', 'december'],
        ],
      ),
      .de => (
        [
          'Montag',
          'Dienstag',
          'Mittwoch',
          'Donnerstag',
        ].followedBy(['Freitag', 'Samstag', 'Sonntag']),
        [
          ...['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli'],
          ...['August', 'September', 'Oktober', 'November', 'Dezember'],
        ],
      ),
      .it => (
        [
          'Lunedì',
          'Martedì',
          'Mercoledì',
          'Giovedì',
        ].followedBy(['Venerdì', 'Sabato', 'Domenica']),
        [
          ...[
            'gennaio',
            'febbraio',
            'marzo',
            'aprile',
            'maggio',
            'giugno',
            'luglio',
          ],
          ...['agosto', 'settembre', 'ottobre', 'novembre', 'dicembre'],
        ],
      ),
      .hr => (
        [
          'Ponedjeljak',
          'Utorak',
          'Srijeda',
          'Četvrtak',
        ].followedBy(['Petak', 'Subota', 'Nedjelja']),
        [
          ...[
            'siječnja',
            'veljače',
            'ožujka',
            'travnja',
            'svibnja',
            'lipnja',
            'srpnja',
          ],
          ...['kolovoza', 'rujna', 'listopada', 'studenoga', 'prosinca'],
        ],
      ),
    };
    final comma = _pick('', '', ',', '', ',');
    final dot = _pick('', '.', '.', day.day == 1 ? 'º' : '', '.');
    return '${weekdays.elementAt(day.weekday - 1)}$comma ${day.day}$dot '
        '${months[day.month - 1]}';
  }
}

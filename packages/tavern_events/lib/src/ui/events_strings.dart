import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum EventsStrings {
  en,
  sl;

  /// The texts in the language [code], or in English.
  static EventsStrings fromCode(String code) => values.asNameMap()[code] ?? en;

  String _pick(String english, String slovenian) => switch (this) {
    .en => english,
    .sl => slovenian,
  };

  String get events => _pick('Events', 'Dogodki');
  String get photos => _pick('Photos', 'Fotografije');
  String get eventsAndPhotos =>
      _pick('Events and photos', 'Dogodki in fotografije');
  String get nothing =>
      _pick('There is nothing here at the moment.', 'Trenutno tu ni ničesar.');
  String get back => _pick('Back', 'Nazaj');
  String get close => _pick('Close', 'Zapri');
  String get previous => _pick('Previous photo', 'Prejšnja fotografija');
  String get next => _pick('Next photo', 'Naslednja fotografija');

  /// Names one of [count] photos of [title].
  String photo(String title, int number, int count) => count == 1
      ? '$title, ${_pick('photo', 'fotografija')}'
      : '$title, ${_pick('photo', 'fotografija')} $number / $count';

  /// Writes when an event is, for someone who reads it at [now].
  String time(EventTime time, DateTime now) {
    final today = DateTime.utc(now.year, now.month, now.day);
    final day = switch (time.day.difference(today).inDays) {
      0 => _pick('Today', 'Danes'),
      1 => _pick('Tomorrow', 'Jutri'),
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
    };
    final dot = _pick('', '.');
    return '${weekdays.elementAt(day.weekday - 1)} ${day.day}$dot '
        '${months[day.month - 1]}';
  }
}

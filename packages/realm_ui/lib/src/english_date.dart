/// Writes dates in English, for the English texts of an app. The other languages
/// write theirs with numbers.
extension EnglishDate on DateTime {
  static const _months = [
    ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
    ...['August', 'September', 'October', 'November', 'December'],
  ];
  static const _days = [
    ...['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'],
    ...['Saturday', 'Sunday'],
  ];

  /// Such as `Dec 26`.
  String get englishMonthDay => '${_months[month - 1].substring(0, 3)} $day';

  /// Such as `Dec 26, 2026`.
  String get englishShort => '$englishMonthDay, $year';

  /// Such as `Saturday, December 26, 2026`.
  String get englishFull =>
      '${_days[weekday - 1]}, ${_months[month - 1]} $day, $year';
}

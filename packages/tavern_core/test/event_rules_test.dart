import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

EventTime _time({DateTime? day, int startsAt = 20 * 60, int? endsAt}) =>
    EventTime(
      day: day ?? DateTime.utc(2026, 12, 31),
      startsAt: startsAt,
      endsAt: endsAt,
    );

void main() {
  test('keeps only the date, and writes the times', () {
    final time = _time(day: DateTime(2026, 12, 31, 15, 30), endsAt: 125);
    expect(time.day, DateTime.utc(2026, 12, 31));
    expect((time.starts, time.ends), ('20:00', '02:05'));
    expect(_time().ends, isNull);
  });

  test('refuses times that do not exist', () {
    for (final bad in [
      () => _time(startsAt: -1),
      () => _time(startsAt: 1440),
      () => _time(endsAt: -1),
      () => _time(endsAt: 1440),
      () => _time(day: DateTime.utc(1999)),
      () => _time(day: DateTime.utc(10000)),
    ]) {
      expect(bad, throwsArgumentError);
    }
  });

  test('is over once it ends, also the next day', () {
    final sameDay = _time(endsAt: 22 * 60);
    expect(sameDay.isOverAt(DateTime(2026, 12, 31, 21, 59)), isFalse);
    expect(sameDay.isOverAt(DateTime(2026, 12, 31, 22)), isTrue);
    final nextDay = _time(endsAt: 2 * 60);
    expect(nextDay.isOverAt(DateTime(2027, 1, 1, 1, 59)), isFalse);
    expect(nextDay.isOverAt(DateTime(2027, 1, 1, 2)), isTrue);
    final aroundTheClock = _time(endsAt: 20 * 60);
    expect(aroundTheClock.isOverAt(DateTime(2027, 1, 1, 19)), isFalse);
  });

  test('without an end, it lasts six hours', () {
    expect(_time().isOverAt(DateTime(2027, 1, 1, 1, 59)), isFalse);
    expect(_time().isOverAt(DateTime(2027, 1, 1, 2)), isTrue);
    expect(_time().isOverAt(DateTime(2026, 12)), isFalse);
  });

  test('times that differ in anything are not equal', () {
    expect(_time(), _time());
    expect(_time().hashCode, _time().hashCode);
    for (final other in [
      _time(day: DateTime.utc(2026, 12, 30)),
      _time(startsAt: 0),
      _time(endsAt: 0),
    ]) {
      expect(other, isNot(_time()));
    }
  });

  test('a title is one line, and a description can have more', () {
    LocalizedText text(String value) =>
        LocalizedText({'en': 'Fine', 'sl': value});
    expect(isEventTitle(text('Kviz')), isTrue);
    expect(isEventTitle(text('a\nb')), isFalse);
    expect(isEventTitle(text('x' * 121)), isFalse);
    expect(isEventDescription(text('a\nb')), isTrue);
    expect(isEventDescription(text('x' * 1001)), isFalse);
  });
}

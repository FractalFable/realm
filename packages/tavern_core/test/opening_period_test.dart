import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

OpeningPeriod _period(String opens, String closes) =>
    OpeningPeriod.parse(opens: opens, closes: closes);

void main() {
  test('reads and writes times', () {
    final period = _period('09:05', '23:59');
    expect((period.opensAt, period.closesAt), (545, 1439));
    expect((period.opens, period.closes), ('09:05', '23:59'));
    expect(OpeningPeriod(opensAt: 545, closesAt: 1439), period);
    for (final bad in ['9:05', '24:00', '12:60', '12:00 ', '', '12.00']) {
      expect(() => _period(bad, '12:00'), throwsArgumentError, reason: bad);
      expect(() => _period('12:00', bad), throwsArgumentError, reason: bad);
    }
    expect(
      () => OpeningPeriod(opensAt: 0, closesAt: 1440),
      throwsArgumentError,
    );
    expect(() => OpeningPeriod(opensAt: -1, closesAt: 0), throwsArgumentError);
  });

  test('closing at or before opening means the next day', () {
    expect(_period('10:00', '23:00').length, 13 * 60);
    expect(_period('17:00', '02:00').length, 9 * 60);
    expect(_period('00:00', '00:00').length, 24 * 60);
  });

  test('finds overlaps, also past midnight and past the last day', () {
    final day = _period('10:00', '14:00');
    final evening = _period('14:00', '02:00');
    final late = _period('01:00', '03:00');
    final allDay = _period('00:00', '00:00');
    expect(OpeningPeriod.overlap([(0, evening), (0, day)]), isFalse);
    expect(OpeningPeriod.overlap([(0, day), (0, day)]), isTrue);
    expect(OpeningPeriod.overlap([(1, late), (0, evening)]), isTrue);
    expect(OpeningPeriod.overlap([(2, late), (0, evening)]), isFalse);
    expect(OpeningPeriod.overlap([(6, evening), (0, late)]), isFalse);
    expect(
      OpeningPeriod.overlap([(6, evening), (0, late)], cycleDays: 7),
      isTrue,
    );
    expect(
      OpeningPeriod.overlap([
        for (var i = 0; i < 7; i++) (i, allDay),
      ], cycleDays: 7),
      isFalse,
    );
    expect(OpeningPeriod.overlap([], cycleDays: 7), isFalse);
  });

  test('knows the weekday of a date', () {
    expect(Weekday.of(DateTime.utc(2026, 12, 21)), Weekday.monday);
    expect(Weekday.of(DateTime.utc(2026, 12, 27)), Weekday.sunday);
  });
}

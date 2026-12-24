import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

void main() {
  test('the hours after midnight belong to the evening before', () {
    expect(
      SalesPeriod.dayOf(DateTime(2027, 1, 1, 4, 59)),
      DateTime.utc(2026, 12, 31),
    );
    expect(SalesPeriod.dayOf(DateTime(2027, 1, 1, 5)), DateTime.utc(2027));
  });

  test('a week starts on Monday, and a month on the first', () {
    final day = DateTime.utc(2026, 12, 30);
    for (final (length, first, end, days) in [
      (PeriodLength.day, day, DateTime.utc(2026, 12, 31), 1),
      (
        PeriodLength.week,
        DateTime.utc(2026, 12, 28),
        DateTime.utc(2027, 1, 4),
        7,
      ),
      (PeriodLength.month, DateTime.utc(2026, 12), DateTime.utc(2027), 31),
    ]) {
      final period = SalesPeriod(length, day);
      expect((period.firstDay, period.end), (first, end));
      expect(period.days, hasLength(days));
      expect(period.next.firstDay, end);
      expect(period.next.previous, period);
      expect(period.contains(first), isTrue);
      expect(period.contains(end), isFalse);
      expect(period.previous.contains(first), isFalse);
    }
  });

  test('every day starts at five, whatever the clocks do', () {
    // Two years have every clock change of any time zone in them.
    var month = SalesPeriod(.month, DateTime.utc(2026));
    for (var i = 0; i < 24; i++, month = month.next) {
      final starts = month.dayStarts;
      expect(starts, hasLength(month.days.length + 1));
      expect(starts.every((s) => !s.isUtc && s.hour == 5), isTrue);
      expect(starts.last.day, 1);
      SalesStatisticsRequest(starts); // Throws if the server would refuse it.
    }
  });
}

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

void main() {
  final wednesday = DateTime.utc(2026, 6, 17, 12);
  OpeningPeriod open(String opens, String closes) =>
      OpeningPeriod.parse(opens: opens, closes: closes);
  Map<String, String> days(OpeningHoursDto hours) => {
    for (final day in reservationDays(hours, wednesday).take(4))
      '${day.date}'.substring(0, 10):
          '${OpeningPeriod.formatTime(day.times.first)} to '
          '${OpeningPeriod.formatTime(day.times.last)}, ${day.times.length}',
  };

  test('goes by the opening hours, and never past midnight', () {
    final hours = OpeningHoursDto(
      weekly: {
        .wednesday: [open('08:00', '14:15'), open('17:10', '17:50')],
        .thursday: [open('17:15', '23:00')],
        .friday: [open('17:00', '02:00')],
        .saturday: [open('10:00', '00:00')],
      },
      specialDays: [SpecialDayDto(date: DateTime.utc(2026, 6, 18))],
    );
    expect(days(hours), {
      // An hour from now, and an hour before they close.
      '2026-06-17': '13:00 to 13:00, 1',
      // Closed on the 18th.
      '2026-06-19': '17:00 to 23:30, 14',
      '2026-06-20': '10:00 to 23:00, 27',
      '2026-06-24': '08:00 to 13:00, 11',
    });
  });

  test('knows that hours can go on where others end', () {
    final aroundTheClock = OpeningHoursDto(
      weekly: {
        for (final day in Weekday.values) day: [open('00:00', '00:00')],
      },
    );
    expect(days(aroundTheClock)['2026-06-18'], '00:00 to 23:30, 48');
    final touching = OpeningHoursDto(
      weekly: {
        .thursday: [open('10:00', '14:00'), open('14:00', '15:00')],
        .friday: [open('18:00', '00:00')],
        .saturday: [open('00:00', '02:00')],
      },
    );
    expect(days(touching), {
      '2026-06-18': '10:00 to 14:00, 9',
      '2026-06-19': '18:00 to 23:30, 12',
      '2026-06-20': '00:00 to 01:00, 3',
      '2026-06-25': '10:00 to 14:00, 9',
    });
  });

  test('takes guests at any time if nobody has said the hours', () {
    final times = reservationDays(OpeningHoursDto(), wednesday);
    expect(times, hasLength(maxReservationDaysAhead + 1));
    expect(times.last.date, DateTime.utc(2026, 8, 16));
    expect(times.last.times, hasLength(48));
    expect(times.first.times.first, 13 * 60);
  });

  test('has no days if the venue is always closed', () {
    final hours = OpeningHoursDto(
      weekly: {
        .monday: [open('10:00', '10:30')],
      },
    );
    expect(reservationDays(hours, wednesday), isEmpty);
  });
}

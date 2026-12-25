import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a name is one visible line', () {
    expect(normalizeReservationName('  Ana Example '), 'Ana Example');
    expect(normalizeReservationName('š' * 60), 'š' * 60);
    final half = String.fromCharCode(0xd83c);
    for (final bad in ['', '  ', 'x' * 61, 'a\nb', 'a\u202eb', 'a$half']) {
      expect(normalizeReservationName(bad), isNull);
    }
  });

  test('a phone number is kept without the signs in between', () {
    for (final (typed, stored) in [
      ('+1 555-010-0123', '+15550100123'),
      (' (01) 555.01/23 ', '015550123'),
      ('555\u2013010', '555010'),
    ]) {
      expect(normalizePhone(typed), stored);
      expect(normalizePhone(stored), stored);
    }
    for (final bad in [
      '',
      '12345',
      '1' * 16,
      '555 0100 ext 1',
      '0+5550100',
      'ana@example.com',
    ]) {
      expect(normalizePhone(bad), isNull, reason: bad);
    }
  });

  test('finds a status by its name', () {
    for (final status in ReservationStatus.values) {
      expect(ReservationStatus.fromName(status.name), status);
    }
    expect(() => ReservationStatus.fromName('Accepted'), throwsArgumentError);
  });

  test('staff can correct themselves, but not what the guest said', () {
    const all = ReservationStatus.values;
    final allowed = {
      for (final from in all)
        from.name: [
          for (final next in all)
            if (from.canBecome(next)) next.name,
        ],
    };
    expect(allowed, {
      'requested': ['accepted', 'declined'],
      'accepted': ['accepted', 'declined', 'arrived'],
      'declined': ['accepted', 'declined'],
      'cancelled': <String>[],
      'arrived': ['accepted', 'declined', 'arrived'],
    });
    expect(all.where((status) => status.isOpen), [
      ReservationStatus.requested,
      ReservationStatus.accepted,
    ]);
  });
}

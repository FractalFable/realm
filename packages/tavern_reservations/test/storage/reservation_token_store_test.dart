import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_reservations/tavern_reservations.dart';

void main() {
  test('the store keeps them all, and survives what it cannot read', () {
    final tokens = ReservationTokenStore.inMemory();
    for (final bad in ['', '{', '{}', '["x"]', '[1]']) {
      expect(ReservationTokenStore.inMemory(bad).load(), isEmpty);
    }
    final all = [for (var i = 0; i < 12; i++) OrderToken.random()]
      ..forEach(tokens.add);
    expect(tokens.load(), all);
    tokens.removeAll({all.first, all.last});
    expect(tokens.load(), all.sublist(1, 11));
  });
}

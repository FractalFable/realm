import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('takes a percentage off to the nearest cent', () {
    for (final (cents, percent, expected) in [
      (380, 50, 190),
      (385, 50, 193), // A half goes up.
      (333, 10, 300), // 299.7
      (199, 25, 149), // 149.25
      (1, 50, 1),
      (1, 51, 0),
      (0, 30, 0),
      (450, 100, 0),
    ]) {
      expect(
        priceWithPercentOff(
          Money(minorUnits: cents, currencyCode: 'EUR'),
          percent,
        ),
        Money(minorUnits: expected, currencyCode: 'EUR'),
        reason: '$cents - $percent %',
      );
    }
  });

  test('knows what a percentage can be', () {
    expect([0, 1, 100, 101].map(isPercentOff), [false, true, true, false]);
  });
}

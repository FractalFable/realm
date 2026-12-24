import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a spot has to be on the plan', () {
    for (final (spot, isOnPlan) in const [
      (TableSpot(x: 0, y: 0), true),
      (TableSpot(x: planColumns - 3, y: planRows - 3), true),
      (TableSpot(x: planColumns - 2, y: 0), false),
      (TableSpot(x: 0, y: planRows - 2), false),
      (TableSpot(x: 0x7fffffffffffffff, y: 0), false),
      (TableSpot(x: 0, y: 0x7fffffffffffffff), false),
      (TableSpot(x: -1, y: 0), false),
      (TableSpot(x: 0, y: -1), false),
      (TableSpot(x: 0, y: 0, width: minTableSize - 1), false),
      (TableSpot(x: 0, y: 0, height: maxTableSize + 1), false),
    ]) {
      expect(spot.isOnPlan, isOnPlan, reason: '$spot');
      expect(spot.onPlan.isOnPlan, isTrue, reason: '$spot');
      expect(spot.onPlan == spot, isOnPlan, reason: '$spot');
    }
  });

  test('a spot is brought back to the nearest one on the plan', () {
    expect(
      const TableSpot(x: 99, y: -5, width: 1, height: 9, shape: .round).onPlan,
      const TableSpot(
        x: planColumns - minTableSize,
        y: 0,
        width: minTableSize,
        height: maxTableSize,
        shape: .round,
      ),
    );
  });

  test('tables side by side do not overlap', () {
    const spot = TableSpot(x: 3, y: 3);
    expect(spot.overlaps(const TableSpot(x: 6, y: 3)), isFalse);
    expect(spot.overlaps(const TableSpot(x: 3, y: 0)), isFalse);
    expect(spot.overlaps(const TableSpot(x: 5, y: 5)), isTrue);
    expect(spot.overlaps(spot), isTrue);
  });

  test('new tables find a gap until the plan is full', () {
    final taken = <TableSpot>[];
    while (true) {
      final next = TableSpot.firstFree(taken);
      expect(next.isOnPlan, isTrue);
      if (next == const TableSpot(x: 0, y: 0)) {
        break;
      }
      expect(taken.any(next.overlaps), isFalse);
      taken.add(next);
    }
    expect(taken, hasLength(15)); // Three rows of five.
  });

  test('refuses a shape that it does not know', () {
    expect(TableShape.fromName('round'), TableShape.round);
    expect(() => TableShape.fromName('star'), throwsArgumentError);
  });
}

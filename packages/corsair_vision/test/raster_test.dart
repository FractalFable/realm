import 'package:corsair_vision/corsair_vision.dart';
import 'package:test/test.dart';

void main() {
  test('says how much of an area is under another one', () {
    const card = Area(100, 100, 100, 140);
    const code = Area(160, 100, 200, 200);
    expect(card.coveredBy(code), closeTo(0.4, 0.001));
    expect(code.coveredBy(card), closeTo(0.14, 0.001));
    expect(card.sharedWith(code), closeTo(0.4, 0.001));
    expect(card.coveredBy(const Area(200, 100, 50, 50)), 0);
  });
}

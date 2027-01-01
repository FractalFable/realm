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

  test('a code in the next place of a grid covers enough of it', () {
    // Measured in a real picture, where the code was read as a card.
    const place = Area(937, 88, 133, 185.6);
    expect(place.coveredBy(const Area(941, 40, 160, 160)), closeTo(0.58, 0.01));
  });
}

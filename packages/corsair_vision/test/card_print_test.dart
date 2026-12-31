import 'dart:convert';

import 'package:corsair_vision/corsair_vision.dart';
import 'package:test/test.dart';

import 'pictures.dart';

void main() {
  test('finds the card that looks the same, also after a file', () {
    final prints = CardPrints.fromBytes(printsOf(200).toBytes());
    expect(prints.cardIds, hasLength(200));
    for (final number in [0, 77, 199]) {
      final page = Drawing(300, 300)..put(cardPicture(number), 120, 90);
      final print = Printer(page.raster).of(const Area(120, 90, 100, 140));
      final [first, second, ...] = prints.closest(print);
      expect(prints.cardIds[first.index], 'TST-$number');
      expect(first.distance, lessThan(0.05));
      expect(second.distance, greaterThan(0.3));
    }
  });

  test('refuses what is no file with prints', () {
    final whole = printsOf(3).toBytes();
    for (final bytes in [
      whole.sublist(0, whole.length - 1),
      whole.sublist(5),
      whole.sublist(0, 0),
      utf8.encode('<html>\n</html>'),
    ]) {
      expect(() => CardPrints.fromBytes(bytes), throwsFormatException);
    }
  });
}

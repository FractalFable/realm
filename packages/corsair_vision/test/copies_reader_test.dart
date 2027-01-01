import 'package:corsair_vision/corsair_vision.dart';
import 'package:corsair_vision/src/copies_reader.dart';
import 'package:test/test.dart';

import 'pictures.dart';

void main() {
  test('is not sure of a digit that changes when the card moves a little', () {
    const copies = [4, 3, 1, 2, 4, 3];
    final page = Drawing(1500, 440);
    for (final (i, count) in copies.indexed) {
      page
        ..put(cardPicture(30 + i).times(2), 20 + i * 240, 60)
        ..fill(20 + i * 240 + 130, 260, 60, 60, 0x101010)
        ..write('$count', 20 + i * 240 + 146, 270, 38, color: 0xFFFFFF);
    }
    // A part of the second one is missing.
    page.fill(404, 272, 8, 10, 0x101010);
    final read = CopiesReader(page.raster).read(
      [for (var i = 0; i < 6; i++) Area(20 + i * 240, 60, 200, 280)],
      most: 4,
      printed: [for (var i = 0; i < 6; i++) const {}],
      deckSize: 50,
    );
    expect(
      [for (final digit in read) digit?.isSure],
      [true, false, true, true, true, true],
    );
  });
}

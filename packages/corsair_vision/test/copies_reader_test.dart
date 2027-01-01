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

  test('needs a digit on each card, but not on what may be no card', () {
    final page = Drawing(1000, 440);
    for (final (i, count) in const [4, 3, 1].indexed) {
      page
        ..put(cardPicture(30 + i).times(2), 20 + i * 240, 60)
        ..fill(20 + i * 240 + 130, 260, 60, 60, 0x101010)
        ..write('$count', 20 + i * 240 + 146, 270, 38, color: 0xFFFFFF);
    }
    // Only a whole deck makes this one sure, because a part of it is missing.
    page.fill(404, 272, 8, 10, 0x101010);
    List<({int copies, bool isSure})?> read({required bool isCard}) =>
        CopiesReader(page.raster).read(
          [for (var i = 0; i < 4; i++) Area(20 + i * 240, 60, 200, 280)],
          most: 4,
          printed: [for (var i = 0; i < 4; i++) const {}],
          areCards: [true, true, true, isCard],
          deckSize: 8,
        );
    expect(read(isCard: false), [
      (copies: 4, isSure: true),
      (copies: 3, isSure: true),
      (copies: 1, isSure: true),
      null,
    ]);
    expect(read(isCard: true)[1], (copies: 3, isSure: false));
  });
}

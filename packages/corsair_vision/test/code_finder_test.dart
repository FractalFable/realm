import 'package:corsair_vision/src/code_finder.dart';
import 'package:test/test.dart';

import 'pictures.dart';

void main() {
  for (final unit in [2, 3, 7]) {
    test('finds a code with units of $unit pixels', () {
      final page = Drawing(500, 400, color: 0x102030)
        ..put(cardPicture(1), 10, 10)
        ..put(codePicture(unit), 200, 50);
      final code = CodeFinder(page.raster).find().single;
      expect(code.left, closeTo(200 + 3 * unit, unit));
      expect(code.top, closeTo(50 + 3 * unit, unit));
      expect(code.width, closeTo(25 * unit, unit));
    });
  }

  test('finds none in cards', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 12; i++) {
      page.put(cardPicture(i), 20 + i % 6 * 112, 10 + i ~/ 6 * 160);
    }
    expect(CodeFinder(page.raster).find(), isEmpty);
  });
}

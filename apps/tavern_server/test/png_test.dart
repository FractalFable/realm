import 'dart:typed_data';

import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'sample_png.dart';

void main() {
  test('keeps a file that has only the picture', () {
    final file = samplePng(
      width: 300,
      height: 70000,
      extra: [
        ...chunk('PLTE', [1, 2, 3]),
        ...chunk('tRNS', [0]),
      ],
    );
    final clean = cleanPng(file)!;
    expect(clean.file, file);
    expect((clean.width, clean.height), (300, 70000));
  });

  test('leaves out everything but the picture', () {
    final place = '46.05N 14.50E'.codeUnits;
    final dirty = samplePng(
      extra: [
        for (final name in ['tEXt', 'iTXt', 'eXIf', 'acTL', 'fdAT', 'XXXX'])
          ...chunk(name, place),
      ],
      after: [...samplePng(), ...place],
    );
    expect(cleanPng(dirty)!.file, samplePng());
  });

  test('refuses what is not a complete PNG file', () {
    final whole = samplePng();
    for (var length = 0; length < whole.length; length++) {
      expect(
        cleanPng(Uint8List.sublistView(whole, 0, length)),
        isNull,
        reason: '$length bytes',
      );
    }
    final picture = chunk('IDAT', [1]);
    final end = chunk('IEND', const []);
    for (final bad in [
      '<svg onload="alert(1)">'.codeUnits,
      [...signature, ...end],
      [...signature, ...picture, ...end],
      [...signature, ...picture, ...header(1, 1), ...end],
      [...signature, ...header(1, 1), ...end],
      [...signature, ...header(1, 1), ...chunk('IDAT', const []), ...end],
      [...signature, ...header(1, 1), ...header(1, 1), ...picture, ...end],
      [...signature, ...header(0, 1), ...picture, ...end],
      [...signature, ...header(1, 0), ...picture, ...end],
      [
        ...signature,
        ...chunk('IHDR', [0, 0, 0, 1]),
        ...picture,
        ...end,
      ],
      [
        ...signature,
        ...header(1, 1),
        ...picture,
        ...chunk('IEND', [1]),
      ],
      [...signature, ...header(1, 1), 0xff, 0xff, 0xff, 0xff, ...picture],
    ]) {
      expect(cleanPng(Uint8List.fromList(bad)), isNull, reason: '$bad');
    }
  });
}

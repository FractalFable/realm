import 'dart:typed_data';

import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'sample_jpeg.dart';

void main() {
  test('keeps a file that has only the picture', () {
    final file = sampleJpeg(width: 1600, height: 900);
    final clean = cleanJpeg(file)!;
    expect(clean.file, file);
    expect((clean.width, clean.height), (1600, 900));
  });

  test('leaves out everything but the picture', () {
    final place = 'Exif 46.05N 14.50E'.codeUnits;
    final dirty = sampleJpeg(
      extra: [
        ...segment(0xe0, 'JFIF'.codeUnits),
        ...segment(0xe1, place),
        ...segment(0xe2, place),
        ...segment(0xed, place),
        ...segment(0xef, place),
        ...segment(0xfe, place),
        0xff, 0xff, // Padding.
      ],
      after: [...sampleJpeg(), ...place],
    );
    expect(cleanJpeg(dirty)!.file, sampleJpeg());
  });

  test('leaves out what stands between or after the scans', () {
    final secret = segment(0xe1, 'where'.codeUnits);
    List<int> file(List<int> extra) => [
      0xff, 0xd8, //
      ...frame(10, 20, marker: 0xc2),
      ...scan,
      ...extra,
      ...segment(0xc4, [1, 2]),
      ...scan,
      ...extra,
      0xff, 0xd9,
    ];
    final clean = cleanJpeg(Uint8List.fromList(file(secret)))!;
    expect(clean.file, file(const []));
    expect((clean.width, clean.height), (10, 20));
  });

  test('keeps how the colours are stored', () {
    final adobe = [...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, 1];
    final file = sampleJpeg(extra: segment(0xee, adobe));
    expect(cleanJpeg(file)!.file, file);
    for (final other in [
      [...adobe, ...'46.05N'.codeUnits],
      'Adobe'.codeUnits,
      'Exif 46.05N '.codeUnits,
    ]) {
      final dirty = sampleJpeg(extra: segment(0xee, other));
      expect(cleanJpeg(dirty)!.file, sampleJpeg());
    }
  });

  test('refuses what is not a complete JPEG file', () {
    final whole = sampleJpeg();
    for (var length = 0; length < whole.length; length++) {
      expect(
        cleanJpeg(Uint8List.sublistView(whole, 0, length)),
        isNull,
        reason: '$length bytes',
      );
    }
    for (final bad in [
      '<svg onload="alert(1)">'.codeUnits,
      [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10],
      [0xff, 0xd8, 0xff, 0xd9],
      [0xff, 0xd8, ...frame(1, 1), 0xff, 0xd9],
      [0xff, 0xd8, ...scan, 0xff, 0xd9],
      [0xff, 0xd8, ...frame(0, 1), ...scan, 0xff, 0xd9],
      [0xff, 0xd8, ...frame(1, 0), ...scan, 0xff, 0xd9],
      [0xff, 0xd8, ...frame(1, 1), ...frame(1, 1), ...scan, 0xff, 0xd9],
      [
        0xff,
        0xd8,
        ...segment(0xc0, [8, 0, 1]),
        ...scan,
        0xff,
        0xd9,
      ],
      [0xff, 0xd8, 0xff, 0xe1, 0, 1, ...frame(1, 1), ...scan, 0xff, 0xd9],
      [0xff, 0xd8, 0, ...frame(1, 1), ...scan, 0xff, 0xd9],
      [0xff, 0xd8, 0xff, 0xd8, ...frame(1, 1), ...scan, 0xff, 0xd9],
    ]) {
      expect(cleanJpeg(Uint8List.fromList(bad)), isNull, reason: '$bad');
    }
  });
}

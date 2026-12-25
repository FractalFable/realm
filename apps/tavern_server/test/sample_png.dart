import 'dart:typed_data';

/// One part of a PNG file. Its checksum is not right.
List<int> chunk(String name, List<int> data) => [
  ..._bytes(data.length),
  ...name.codeUnits,
  ...data,
  0, 0, 0, 0, //
];

/// The size of the picture, with 8 bits for each color and for transparency.
List<int> header(int width, int height) =>
    chunk('IHDR', [..._bytes(width), ..._bytes(height), 8, 6, 0, 0, 0]);

/// How each PNG file starts.
const signature = [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10];

/// The structure of a PNG file, with [extra] parts before the picture.
Uint8List samplePng({
  int width = 512,
  int height = 200,
  int pictureLength = 3,
  List<int> extra = const [],
  List<int> after = const [],
}) => Uint8List.fromList([
  ...signature,
  ...header(width, height),
  ...extra,
  ...chunk('IDAT', List.filled(pictureLength, 7)),
  ...chunk('IEND', const []),
  ...after,
]);

List<int> _bytes(int value) => [
  for (final shift in const [24, 16, 8, 0]) value >> shift & 0xff,
];

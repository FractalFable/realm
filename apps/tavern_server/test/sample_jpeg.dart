import 'dart:typed_data';

/// One part of a JPEG file.
List<int> segment(int marker, List<int> data) => [
  0xff,
  marker,
  (data.length + 2) >> 8,
  (data.length + 2) & 0xff,
  ...data,
];

/// The size of the picture. The rest says that it has one colour.
List<int> frame(int width, int height, {int marker = 0xc0}) => segment(marker, [
  8,
  height >> 8,
  height & 0xff,
  width >> 8,
  width & 0xff,
  1, 1, 0x11, 0, //
]);

/// The picture itself, with an 0xff in it and a restart marker.
const scan = [
  0xff, 0xda, 0, 8, 1, 1, 0, 0, 63, 0, //
  1, 2, 0xff, 0, 3, 0xff, 0xd0, 4,
];

/// The structure of a JPEG file, with [extra] parts before the picture.
Uint8List sampleJpeg({
  int width = 1200,
  int height = 800,
  List<int> extra = const [],
  List<int> after = const [],
}) => Uint8List.fromList([
  0xff, 0xd8, //
  ...extra,
  ...segment(0xdb, List.filled(65, 1)),
  ...frame(width, height),
  ...scan,
  0xff, 0xd9,
  ...after,
]);

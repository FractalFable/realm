import 'dart:convert';
import 'dart:typed_data';

/// Puts text [files], by name, into a ZIP file that says it is from [time].
///
/// It does not compress them, because notes are short, and every program can
/// open such a file.
Uint8List zipTexts(Map<String, String> files, {required DateTime time}) {
  final out = BytesBuilder(copy: false);
  final index = BytesBuilder(copy: false);
  // ZIP counts years from 1980, and seconds in twos.
  final date = (time.year - 1980) << 9 | time.month << 5 | time.day;
  final clock = time.hour << 11 | time.minute << 5 | time.second ~/ 2;
  for (final MapEntry(key: name, value: text) in files.entries) {
    final nameBytes = utf8.encode(name);
    final bytes = utf8.encode(text);
    final start = out.length;
    final common = [
      ..._two(20), // Any program since 1993 can read it.
      ..._two(0x0800), // The name is UTF-8.
      ..._two(0), // Not compressed.
      ..._two(clock),
      ..._two(date),
      ..._four(crc32(bytes)),
      ..._four(bytes.length),
      ..._four(bytes.length),
      ..._two(nameBytes.length),
      ..._two(0),
    ];
    out
      ..add([0x50, 0x4b, 3, 4, ...common, ...nameBytes])
      ..add(bytes);
    index.add([
      ...[0x50, 0x4b, 1, 2],
      ..._two(20),
      ...common,
      ..._two(0), // No comment.
      ..._two(0), // The first and only part.
      ..._two(0),
      ..._four(0),
      ..._four(start),
      ...nameBytes,
    ]);
  }
  final start = out.length;
  final length = index.length;
  out
    ..add(index.takeBytes())
    ..add([
      ...[0x50, 0x4b, 5, 6],
      ..._two(0),
      ..._two(0),
      ..._two(files.length),
      ..._two(files.length),
      ..._four(length),
      ..._four(start),
      ..._two(0),
    ]);
  return out.takeBytes();
}

List<int> _two(int value) => [value & 0xff, value >> 8 & 0xff];

List<int> _four(int value) => [..._two(value & 0xffff), ..._two(value >>> 16)];

final Uint32List _table = Uint32List.fromList([
  for (var n = 0; n < 256; n++) _entry(n),
]);

int _entry(int n) {
  var value = n;
  for (var i = 0; i < 8; i++) {
    value = value.isOdd ? 0xedb88320 ^ (value >>> 1) : value >>> 1;
  }
  return value;
}

/// The checksum that ZIP files have.
int crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc = _table[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  }
  return crc ^ 0xffffffff;
}

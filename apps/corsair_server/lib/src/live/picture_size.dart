import 'dart:typed_data';

/// How many pixels the JPEG or PNG file in [bytes] says that it has, or `null`
/// if it is neither. A small file can be a huge picture, which would take all
/// memory of whoever opens it.
({int width, int height})? pictureSize(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  if (bytes.length >= 24 &&
      data.getUint32(0) == 0x89504E47 &&
      data.getUint32(4) == 0x0D0A1A0A &&
      data.getUint32(12) == 0x49484452) {
    return (width: data.getUint32(16), height: data.getUint32(20));
  }
  if (bytes.length < 4 || data.getUint16(0) != 0xFFD8) return null;
  // A JPEG file is a list of parts, each with its length. One of them has the
  // size.
  var at = 2;
  while (at + 9 <= bytes.length && bytes[at] == 0xFF) {
    final part = bytes[at + 1];
    if (part == 0xFF) {
      at++; // Only fills up.
      continue;
    }
    final length = data.getUint16(at + 2);
    // These have no length, and what a file claims to be one could hide the size.
    // None of them belongs before it.
    if (part <= 0x01 || part >= 0xD0 && part <= 0xDA || length < 2) return null;
    final isSize =
        part >= 0xC0 &&
        part <= 0xCF &&
        part != 0xC4 &&
        part != 0xC8 &&
        part != 0xCC;
    if (isSize) {
      return (width: data.getUint16(at + 7), height: data.getUint16(at + 5));
    }
    at += 2 + length;
  }
  return null;
}

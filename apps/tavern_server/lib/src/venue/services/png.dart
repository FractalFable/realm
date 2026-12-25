import 'dart:typed_data';

/// A PNG file that holds nothing but its picture.
typedef Png = ({Uint8List file, int width, int height});

/// [file] with only what is needed to draw it, or `null` if it is not a
/// complete PNG file.
///
/// Everything else goes, such as texts, where a photo was taken, further
/// pictures of an animation, and whatever comes after its end.
Png? cleanPng(Uint8List file) {
  if (file.length < _signature.length ||
      Iterable<int>.generate(_signature.length)
          .any((i) => file[i] != _signature[i])) {
    return null;
  }
  final data = ByteData.sublistView(file);
  final kept = BytesBuilder(copy: false)..add(_signature);
  ({int width, int height})? size;
  var hasPicture = false;
  var at = _signature.length;
  // Each part has a length, a name, its data, and a checksum.
  while (at + 12 <= file.length) {
    final length = data.getUint32(at);
    final end = at + 12 + length;
    if (end > file.length) {
      return null;
    }
    final name = String.fromCharCodes(file, at + 4, at + 8);
    // The size comes first, and once.
    if ((name == 'IHDR') != (size == null)) {
      return null;
    }
    if (name == 'IHDR') {
      if (length != 13) {
        return null;
      }
      size = (width: data.getUint32(at + 8), height: data.getUint32(at + 12));
      if (size.width == 0 || size.height == 0) {
        return null;
      }
    }
    if (_needed.contains(name)) {
      kept.add(Uint8List.sublistView(file, at, end));
    }
    hasPicture |= name == 'IDAT' && length > 0;
    if (name == 'IEND') {
      return length == 0 && hasPicture
          ? (file: kept.takeBytes(), width: size!.width, height: size.height)
          : null;
    }
    at = end;
  }
  return null;
}

const _signature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

/// Size, colors, transparency, the picture, and the end.
const _needed = {'IHDR', 'PLTE', 'tRNS', 'IDAT', 'IEND'};

import 'dart:convert';
import 'dart:typed_data';

import 'zip.dart';

/// A file in a ZIP file. It is only unpacked when somebody asks for [bytes].
final class ZippedFile {
  ZippedFile._(
    this._zip, {
    required this.name,
    required this.size,
    required this.modified,
    required this._start,
    required this._packedSize,
    required this._method,
    required this._checksum,
    required this._isEncrypted,
  });

  final Uint8List _zip;
  final int _start;
  final int _packedSize;
  final int _method;
  final int _checksum;
  final bool _isEncrypted;

  /// Its path, with `/` between folders.
  final String name;

  /// How many bytes it has once it is unpacked.
  final int size;

  /// When it was last changed, in the time zone of this device: ZIP has none.
  final DateTime modified;

  /// Unpacks it. Throws a [FormatException] if it is damaged or has a password.
  Uint8List bytes() {
    if (_isEncrypted) {
      throw const FormatException('The file has a password.');
    }
    if (_four(_zip, _start) != 0x04034b50) {
      throw const FormatException('The file is not where it should be.');
    }
    final from =
        _start + 30 + _two(_zip, _start + 26) + _two(_zip, _start + 28);
    final packed = _part(_zip, from, from + _packedSize);
    final bytes = switch (_method) {
      0 => packed,
      8 => inflate(packed, size: size),
      _ => throw const FormatException('Packed in an unknown way.'),
    };
    if (bytes.length != size || crc32(bytes) != _checksum) {
      throw const FormatException('The file is damaged.');
    }
    return bytes;
  }
}

/// The files in [zip], without its folders. Throws a [FormatException] if it is
/// no ZIP file, or one with more than 4 GB or 65,534 files.
List<ZippedFile> unzip(Uint8List zip) {
  int two(int at) => _two(zip, at);
  int four(int at) => _four(zip, at);
  // The index is at the end, and only a comment may come after it.
  var end = zip.length - 22;
  while (four(end) != 0x06054b50) {
    end--;
  }
  final files = <ZippedFile>[];
  final start = four(end + 16);
  final count = two(end + 10);
  if (count == 0xffff || start == 0xffffffff) {
    throw const FormatException('Too large for this reader.');
  }
  var at = start;
  for (var left = count; left > 0; left--) {
    if (four(at) != 0x02014b50) {
      throw const FormatException('The index of the ZIP file is damaged.');
    }
    final nameEnd = at + 46 + two(at + 28);
    final nameBytes = _part(zip, at + 46, nameEnd);
    final name = _name(nameBytes).replaceAll(r'\', '/');
    final date = two(at + 14);
    final clock = two(at + 12);
    if (!name.endsWith('/')) {
      files.add(
        ZippedFile._(
          zip,
          name: name,
          size: four(at + 24),
          modified: DateTime(
            1980 + (date >> 9),
            date >> 5 & 15,
            date & 31,
            clock >> 11,
            clock >> 5 & 63,
            (clock & 31) * 2,
          ),
          start: four(at + 42),
          packedSize: four(at + 20),
          method: two(at + 10),
          checksum: four(at + 16),
          isEncrypted: two(at + 8).isOdd,
        ),
      );
    }
    at = nameEnd + two(at + 30) + two(at + 32);
  }
  if (at - start != four(end + 12)) {
    throw const FormatException('The index of the ZIP file is not complete.');
  }
  return files;
}

/// Most programs write UTF-8, also those that do not say so.
String _name(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

// A damaged file sends the reader to places that are not there. The compiler for
// the Web leaves out the checks of lists, so everything here checks for itself.

int _two(Uint8List bytes, int at) {
  final part = _part(bytes, at, at + 2);
  return part[0] | part[1] << 8;
}

int _four(Uint8List bytes, int at) =>
    _two(bytes, at) + _two(bytes, at + 2) * 0x10000;

Uint8List _part(Uint8List bytes, int from, int to) =>
    from < 0 || to < from || to > bytes.length
    ? throw const FormatException('The ZIP file is damaged.')
    : Uint8List.sublistView(bytes, from, to);

const _lengthBase = [
  ...[3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59],
  ...[67, 83, 99, 115, 131, 163, 195, 227, 258],
];
const _lengthBits = [
  ...[0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4],
  ...[5, 5, 5, 5, 0],
];
const _distanceBase = [
  ...[1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513],
  ...[769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577],
];
const _distanceBits = [
  ...[0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10],
  ...[11, 11, 12, 12, 13, 13],
];

/// The order in which the lengths of the codes for code lengths come.
const _order = [
  ...[16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15],
];

/// Unpacks what was packed with DEFLATE (RFC 1951) into [size] bytes. Throws a
/// [FormatException] if it is damaged or has another size.
Uint8List inflate(Uint8List packed, {required int size}) {
  // More than DEFLATE can pack, so do not even ask for the memory.
  if (size > packed.length * 1040) {
    throw const FormatException('The size is wrong.');
  }
  final out = Uint8List(size);
  final bits = _Bits(packed);
  var length = 0;
  void checkRoom(int count) {
    if (length + count > size) {
      throw const FormatException('The size is wrong.');
    }
  }

  bool isLast;
  do {
    isLast = bits.read(1) == 1;
    final _Codes literals;
    final _Codes distances;
    switch (bits.read(2)) {
      case 0:
        final part = bits.readStored();
        checkRoom(part.length);
        out.setAll(length, part);
        length += part.length;
        continue;
      case 1:
        literals = _Codes([
          ...List.filled(144, 8),
          ...List.filled(112, 9),
          ...List.filled(24, 7),
          ...List.filled(8, 8),
        ]);
        distances = _Codes(List.filled(30, 5));
      case 2:
        (literals, distances) = _readCodes(bits);
      default:
        throw const FormatException('Unknown kind of block.');
    }
    while (true) {
      final symbol = literals.read(bits);
      if (symbol < 256) {
        checkRoom(1);
        out[length++] = symbol;
      } else if (symbol == 256) {
        break;
      } else {
        final count = _longer(symbol - 257, _lengthBase, _lengthBits, bits);
        checkRoom(count);
        final distance = distances.read(bits);
        final from =
            length - _longer(distance, _distanceBase, _distanceBits, bits);
        if (from < 0) {
          throw const FormatException('Nothing is there yet.');
        }
        // One by one, because it may repeat what it has just written.
        for (var i = 0; i < count; i++) {
          out[length++] = out[from + i];
        }
      }
    }
  } while (!isLast);
  if (length != size) {
    throw const FormatException('The size is wrong.');
  }
  return out;
}

int _longer(int symbol, List<int> base, List<int> extra, _Bits bits) =>
    symbol < base.length
    ? base[symbol] + bits.read(extra[symbol])
    : throw const FormatException('Unknown length.');

(_Codes, _Codes) _readCodes(_Bits bits) {
  final literals = bits.read(5) + 257;
  final distances = bits.read(5) + 1;
  final count = bits.read(4) + 4;
  final ofLengths = List.filled(19, 0);
  for (var i = 0; i < count; i++) {
    ofLengths[_order[i]] = bits.read(3);
  }
  final codes = _Codes(ofLengths);
  final lengths = <int>[];
  while (lengths.length < literals + distances) {
    final symbol = codes.read(bits);
    switch (symbol) {
      case 16 when lengths.isNotEmpty:
        lengths.addAll(List.filled(3 + bits.read(2), lengths.last));
      case 17:
        lengths.addAll(List.filled(3 + bits.read(3), 0));
      case 18:
        lengths.addAll(List.filled(11 + bits.read(7), 0));
      case 16:
        throw const FormatException('Nothing to repeat.');
      default:
        lengths.add(symbol);
    }
  }
  return (
    _Codes(lengths.sublist(0, literals)),
    _Codes(lengths.sublist(literals, literals + distances)),
  );
}

/// Huffman codes, given by how many bits each symbol has.
final class _Codes {
  _Codes(List<int> lengths) {
    for (var bits = 1; bits < 16; bits++) {
      for (final (symbol, length) in lengths.indexed) {
        if (length == bits) {
          _symbols.add(symbol);
          _counts[bits]++;
        }
      }
    }
  }

  final List<int> _counts = List.filled(16, 0);
  final List<int> _symbols = [];

  int read(_Bits bits) {
    var code = 0;
    var first = 0;
    var index = 0;
    for (var length = 1; length < 16; length++) {
      code |= bits.read(1);
      final count = _counts[length];
      if (code - first < count) {
        return _symbols[index + code - first];
      }
      index += count;
      first = first + count << 1;
      code <<= 1;
    }
    throw const FormatException('Unknown code.');
  }
}

final class _Bits(final Uint8List _bytes) {
  int _at = 0;
  int _held = 0;
  int _count = 0;

  int read(int count) {
    while (_count < count) {
      if (_at >= _bytes.length) {
        throw const FormatException('The end is missing.');
      }
      _held |= _bytes[_at++] << _count;
      _count += 8;
    }
    final value = _held & (1 << count) - 1;
    _held >>= count;
    _count -= count;
    return value;
  }

  /// A part that is not packed. It starts with the next whole byte.
  Uint8List readStored() {
    _held = 0;
    _count = 0;
    final length = _two(_bytes, _at);
    if (length ^ 0xffff != _two(_bytes, _at + 2)) {
      throw const FormatException('The length is wrong.');
    }
    final start = _at + 4;
    return _part(_bytes, start, _at = start + length);
  }
}

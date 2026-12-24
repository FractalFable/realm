import 'dart:typed_data';

/// A JPEG file that holds nothing but its picture.
typedef Jpeg = ({Uint8List file, int width, int height});

/// [file] with only what is needed to draw it, or `null` if it is not a
/// complete JPEG file.
///
/// Everything else goes, such as where and when a phone took the photo, a
/// preview from before it was cropped, and whatever comes after its end. The
/// apps have already turned it the right way up.
Jpeg? cleanJpeg(Uint8List file) {
  if (file.length < 4 || file[0] != 0xff || file[1] != _start) {
    return null;
  }
  final kept = BytesBuilder(copy: false)..add(const [0xff, _start]);
  ({int width, int height})? size;
  var hasPicture = false;
  var at = 2;
  while (true) {
    // Any number of 0xff can come before a marker.
    if (at >= file.length || file[at] != 0xff) {
      return null;
    }
    while (at < file.length && file[at] == 0xff) {
      at++;
    }
    if (at >= file.length) {
      return null;
    }
    final marker = file[at++];
    if (marker == _end) {
      if (size == null || !hasPicture) {
        return null;
      }
      kept.add(const [0xff, _end]);
      return (file: kept.takeBytes(), width: size.width, height: size.height);
    }
    if (marker < 0xc0 || marker >= 0xd0 && marker <= _start) {
      return null; // Nothing that can stand here.
    }
    if (at + 2 > file.length) {
      return null;
    }
    final next = at + (file[at] << 8 | file[at + 1]);
    if (next < at + 2 || next > file.length) {
      return null;
    }
    if (_isFrame(marker)) {
      // Precision, height, width, and the number of colours.
      if (size != null || next < at + 8) {
        return null;
      }
      size = (
        height: file[at + 3] << 8 | file[at + 4],
        width: file[at + 5] << 8 | file[at + 6],
      );
      if (size.width == 0 || size.height == 0) {
        return null;
      }
    }
    var end = next;
    if (marker == _scan) {
      hasPicture = true;
      end = _endOfScan(file, next);
    }
    if (_isNeeded(marker) || marker == _adobe && _isAdobe(file, at, end)) {
      kept
        ..add([0xff, marker])
        ..add(Uint8List.sublistView(file, at, end));
    }
    at = end;
  }
}

const _start = 0xd8;
const _end = 0xd9;
const _scan = 0xda;

/// Says how the colours are stored, if it is what Adobe defined.
const _adobe = 0xee;

/// Whether [marker] starts the size of the picture. Three others in this range
/// are tables.
bool _isFrame(int marker) =>
    marker >= 0xc0 &&
    marker <= 0xcf &&
    !const {0xc4, 0xc8, 0xcc}.contains(marker);

/// Not the data of applications (0xe0 to 0xef), extensions, or comments.
bool _isNeeded(int marker) => marker < 0xe0;

/// Whether the part from [at] to [end] is Adobe's, with nothing added: a length
/// of 14, the name, and 7 bytes of numbers.
bool _isAdobe(Uint8List file, int at, int end) =>
    end - at == 14 && String.fromCharCodes(file, at + 2, at + 7) == 'Adobe';

/// Where the next marker after the picture data at [from] is, or the end of the
/// file. In the data, 0xff is followed by 0, or by a restart marker.
int _endOfScan(Uint8List file, int from) {
  for (var at = from; at + 1 < file.length; at++) {
    if (file[at] == 0xff) {
      final after = file[at + 1];
      if (after != 0 && !(after >= 0xd0 && after <= 0xd7)) {
        return at;
      }
    }
  }
  return file.length;
}

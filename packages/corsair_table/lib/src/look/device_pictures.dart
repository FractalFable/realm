import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'picture_files.dart';
import 'player_look.dart';

/// Whether [pickPicture] can ask the player for a file. Where it cannot, there
/// is [findPictures].
const bool canPickPicture = false;

/// Only a browser has a window for this. Gives `null`.
Future<PictureFile?> pickPicture() => Future.value();

/// The newest pictures in the downloads of this Windows computer.
Future<List<PictureFile>> findPictures() =>
    switch (Platform.environment['USERPROFILE']) {
      final home? when Platform.isWindows => findPicturesIn(
        Directory('$home/Downloads'),
      ),
      _ => Future.value(const []),
    };

/// The newest pictures in [folder]: at most [max] of them, and no more than
/// [maxTotal] bytes, because the player looks at all of them at once.
Future<List<PictureFile>> findPicturesIn(
  Directory folder, {
  int max = 12,
  int maxTotal = 90 * 1024 * 1024,
}) async {
  final kinds = RegExp(r'\.(png|jpe?g|webp|gif|bmp)$', caseSensitive: false);
  final files = <(File, FileStat)>[];
  try {
    await for (final entry in folder.list()) {
      if (entry is File && kinds.hasMatch(entry.path)) {
        // One that is gone by now has a size of -1.
        final stat = entry.statSync();
        if (stat.size > 0) files.add((entry, stat));
      }
    }
  } on FileSystemException {
    // Those that were found before still count.
  }
  files.sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
  final found = <PictureFile>[];
  var total = 0;
  for (final (file, stat) in files) {
    if (found.length == max) break;
    if (total + stat.size > maxTotal) continue;
    total += stat.size;
    found.add(
      PictureFile(name: file.uri.pathSegments.last, bytes: await _read(file)),
    );
  }
  return found;
}

Future<Uint8List?> _read(File file) async {
  try {
    return await file.readAsBytes();
  } on FileSystemException {
    return null;
  }
}

/// How much larger than [LookKind.maxBytes] a picture can be here. Flutter
/// writes only PNG files, and a computer has more room than a browser.
const _roomier = 10;

/// [bytes] as a PNG file that is small enough for [kind].
Future<Uint8List?> preparePicture(Uint8List bytes, LookKind kind) async {
  // A picture with a lot in it gets smaller.
  for (final part in const [1.0, 0.75, 0.5, 0.35]) {
    final file = await _draw(bytes, (kind.maxSide * part).round());
    if (file == null || file.length <= kind.maxBytes * _roomier) return file;
  }
  return null;
}

/// A new drawing of [bytes], with nothing in the file but the picture.
Future<Uint8List?> _draw(Uint8List bytes, int maxSide) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        final scale = math.min(1, maxSide / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: .png);
    return png == null ? null : Uint8List.sublistView(png);
    // Flutter throws its own types for what is no picture.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

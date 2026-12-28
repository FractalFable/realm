import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'picture_files.dart';
import 'player_look.dart';

/// The way to `windows/runner/picture_picker.cpp` of the app.
const picturePicker = MethodChannel('corsair/pictures');

/// Larger than any photo.
const _maxBytes = 100 * 1024 * 1024;

/// Asks the player for a picture in a window of Windows. Gives `null` if they
/// choose none, and outside of the Windows app.
Future<PictureFile?> pickPicture() async {
  final String? path;
  try {
    path = await picturePicker.invokeMethod<String>('pick');
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  if (path == null) return null;
  final file = File(path);
  Uint8List? bytes;
  try {
    if (await file.length() <= _maxBytes) bytes = await file.readAsBytes();
  } on FileSystemException {
    // It is gone, or belongs to somebody else.
  }
  return PictureFile(name: file.uri.pathSegments.last, bytes: bytes);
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

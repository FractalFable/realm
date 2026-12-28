import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'device_pictures.dart'
    if (dart.library.js_interop) 'device_pictures_web.dart';
import 'player_look.dart';

/// A file that the player has chosen.
class const PictureFile({
  required final String name,

  /// What is in it, or `null` if it cannot be read.
  required final Uint8List? bytes,
});

/// Where the player's own pictures come from.
abstract interface class PictureFiles {
  /// Asks the player for a picture, or gives `null` if they choose none. Call
  /// this straight from their tap, or the browser refuses.
  Future<PictureFile?> pick();

  /// Makes [bytes] small enough for [kind], without anything in the file but
  /// the picture. Gives `null` for what is no picture.
  Future<Uint8List?> prepare(Uint8List bytes, LookKind kind);

  /// The part [crop] of the picture in [bytes], in the shape of a card and not
  /// larger than any is shown. Gives `null` for what is no picture.
  Future<Uint8List?> cutCard(Uint8List bytes, PictureCrop crop);
}

/// How many pixels a picture of a card has at most, in the shape of a card.
const cardPictureSize = Size(744, 1039);

/// The files of this device.
final class const DevicePictureFiles() implements PictureFiles {
  @override
  Future<PictureFile?> pick() => pickPicture();

  @override
  Future<Uint8List?> prepare(Uint8List bytes, LookKind kind) =>
      preparePicture(bytes, kind);

  @override
  Future<Uint8List?> cutCard(Uint8List bytes, PictureCrop crop) =>
      cutCardPicture(bytes, crop, cardPictureSize);
}

/// Files in memory. For tests and previews.
final class FakePictureFiles implements PictureFiles {
  /// What [pick] gives.
  PictureFile? picked;

  /// Whether files are pictures.
  bool isReadable = true;

  @override
  Future<PictureFile?> pick() async => picked;

  @override
  Future<Uint8List?> prepare(Uint8List bytes, LookKind kind) async =>
      isReadable ? bytes : null;

  @override
  Future<Uint8List?> cutCard(Uint8List bytes, PictureCrop crop) async =>
      isReadable ? bytes : null;
}

import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../look/player_look.dart';
import 'device_pictures.dart'
    if (dart.library.js_interop) 'device_pictures_web.dart';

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
  /// the picture. Gives `null` for what is no picture. [maxBytes] is for one that
  /// has to be smaller than on this device.
  Future<Uint8List?> prepare(Uint8List bytes, LookKind kind, {int? maxBytes});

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
  Future<Uint8List?> prepare(Uint8List bytes, LookKind kind, {int? maxBytes}) =>
      preparePicture(bytes, kind, maxBytes: maxBytes);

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
  Future<Uint8List?> prepare(
    Uint8List bytes,
    LookKind kind, {
    int? maxBytes,
  }) async => !isReadable
      ? null
      : maxBytes != null && bytes.length > maxBytes
      ? Uint8List.sublistView(bytes, 0, maxBytes)
      : bytes;

  @override
  Future<Uint8List?> cutCard(Uint8List bytes, PictureCrop crop) async =>
      isReadable ? bytes : null;
}

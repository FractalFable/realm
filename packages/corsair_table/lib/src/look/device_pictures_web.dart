import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Offset, Rect, Size;
import 'package:web/web.dart';

import 'picture_files.dart';
import 'player_look.dart';

/// Asks the player for a picture. Gives `null` if they choose none.
Future<PictureFile?> pickPicture() {
  final input = HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..hidden = true.toJS;
  final chosen = Completer<PictureFile?>();
  void finish(FutureOr<PictureFile?> file) {
    if (!chosen.isCompleted) {
      chosen.complete(file);
    }
    input.remove();
  }

  input
    ..onChange.listen(
      (_) => finish(switch (input.files?.item(0)) {
        null => null,
        final file => _read(file),
      }),
    )
    ..addEventListener('cancel', ((Event _) => finish(null)).toJS);
  // Safari on an iPhone answers only for one that is on the page.
  document.body!.append(input);
  input.click();
  return chosen.future;
}

Future<PictureFile> _read(File file) async {
  Uint8List? bytes;
  try {
    bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
    // The browser throws its own types, such as for a file that is gone.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    bytes = null;
  }
  return PictureFile(name: file.name, bytes: bytes);
}

/// [bytes] as a JPEG file that is as small as [kind] asks for.
Future<Uint8List?> preparePicture(Uint8List bytes, LookKind kind) =>
    _withPicture(bytes, (bitmap) async {
      final whole = Size(bitmap.width.toDouble(), bitmap.height.toDouble());
      // A picture with a lot in it gets smaller before it gets ugly.
      for (final (part, quality) in const [
        (1.0, 0.85),
        (1.0, 0.7),
        (0.75, 0.7),
        (0.5, 0.65),
        (0.35, 0.5),
      ]) {
        final scale = math.min(
          1,
          (kind.maxSide * part).round() / whole.longestSide,
        );
        final file = await _draw(
          bitmap,
          Offset.zero & whole,
          whole * scale.toDouble(),
          quality,
        );
        if (file == null) return null;
        if (file.size <= kind.maxBytes) return file;
      }
      return null;
    });

/// The part [crop] of the picture in [bytes], in the shape of [most] and not
/// larger.
Future<Uint8List?> cutCardPicture(
  Uint8List bytes,
  PictureCrop crop,
  Size most,
) => _withPicture(bytes, (bitmap) {
  final part = crop.partOf(
    Size(bitmap.width.toDouble(), bitmap.height.toDouble()),
    most,
  );
  return _draw(bitmap, part, most * math.min(1, part.width / most.width), 0.88);
});

/// The file that [draw] makes of the picture in [bytes], or `null` if that is
/// none.
Future<Uint8List?> _withPicture(
  Uint8List bytes,
  Future<Blob?> Function(ImageBitmap bitmap) draw,
) async {
  ImageBitmap? bitmap;
  try {
    bitmap = await window
        .createImageBitmap(
          Blob([bytes.toJS].toJS),
          // The right way up, because the file will no longer say which is.
          ImageBitmapOptions(imageOrientation: 'from-image'),
        )
        .toDart;
    final file = await draw(bitmap);
    return (await file?.arrayBuffer().toDart)?.toDart.asUint8List();
    // The browser throws its own types, for what is not a picture and when it
    // runs out of memory.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return null;
  } finally {
    bitmap?.close();
  }
}

/// A new drawing of the [part] of [bitmap] has no place or date in it.
Future<Blob?> _draw(ImageBitmap bitmap, Rect part, Size size, double quality) {
  final width = math.max(1, size.width.round());
  final height = math.max(1, size.height.round());
  final canvas = HTMLCanvasElement()
    ..width = width
    ..height = height;
  final context = canvas.getContext('2d') as CanvasRenderingContext2D?;
  if (context == null) return Future.value();
  context
    // JPEG has no transparency, and would show it black.
    ..fillStyle = 'white'.toJS
    ..fillRect(0, 0, width, height)
    ..imageSmoothingQuality = 'high'
    ..drawImage(
      bitmap,
      part.left,
      part.top,
      part.width,
      part.height,
      0,
      0,
      width,
      height,
    );
  final blob = Completer<Blob?>();
  void keep(Blob? file) => blob.complete(file);
  canvas.toBlob(keep.toJS, 'image/jpeg', quality.toJS);
  return blob.future;
}

import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart';

import 'picture_files.dart';
import 'player_look.dart';

/// Whether [pickPicture] can ask the player for a file. Where it cannot, there
/// is [findPictures].
const bool canPickPicture = true;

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

/// A page cannot look into the downloads.
Future<List<PictureFile>> findPictures() async => const [];

/// [bytes] as a JPEG file that is as small as [kind] asks for.
Future<Uint8List?> preparePicture(Uint8List bytes, LookKind kind) async {
  ImageBitmap? bitmap;
  try {
    bitmap = await window
        .createImageBitmap(
          Blob([bytes.toJS].toJS),
          // The right way up, because the file will no longer say which is.
          ImageBitmapOptions(imageOrientation: 'from-image'),
        )
        .toDart;
    // A picture with a lot in it gets smaller before it gets ugly.
    for (final (part, quality) in const [
      (1.0, 0.85),
      (1.0, 0.7),
      (0.75, 0.7),
      (0.5, 0.65),
      (0.35, 0.5),
    ]) {
      final file = await _draw(bitmap, (kind.maxSide * part).round(), quality);
      if (file == null) return null;
      if (file.size <= kind.maxBytes) {
        return (await file.arrayBuffer().toDart).toDart.asUint8List();
      }
    }
    return null;
    // The browser throws its own types, for what is not a picture and when it
    // runs out of memory.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return null;
  } finally {
    bitmap?.close();
  }
}

/// A new drawing of [bitmap] has no place or date in it.
Future<Blob?> _draw(ImageBitmap bitmap, int maxSide, double quality) {
  final scale = math.min(1, maxSide / math.max(bitmap.width, bitmap.height));
  final width = math.max(1, (bitmap.width * scale).round());
  final height = math.max(1, (bitmap.height * scale).round());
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
    ..drawImage(bitmap, 0, 0, width, height);
  final blob = Completer<Blob?>();
  void keep(Blob? file) => blob.complete(file);
  canvas.toBlob(keep.toJS, 'image/jpeg', quality.toJS);
  return blob.future;
}

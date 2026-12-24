import 'dart:async';
import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:tavern_core/tavern_core.dart';
import 'package:web/web.dart';

import 'photo_picker.dart';

/// Opens the browser's window for files.
final class BrowserPhotoPicker implements PhotoPicker {
  /// Creates the picker.
  const BrowserPhotoPicker();

  @override
  Future<List<PhotoFile>> pick({required bool isMultiple}) {
    final input = HTMLInputElement()
      ..type = 'file'
      ..accept = 'image/*'
      ..multiple = isMultiple
      ..hidden = true.toJS;
    final chosen = Completer<List<PhotoFile>>();
    void finish(List<PhotoFile> files) {
      if (!chosen.isCompleted) {
        chosen.complete(files);
      }
      input.remove();
    }

    input
      ..onChange.listen((_) {
        final files = input.files;
        finish([
          for (var i = 0; i < (files?.length ?? 0); i++)
            _BrowserFile(files!.item(i)!),
        ]);
      })
      ..addEventListener('cancel', ((Event _) => finish(const [])).toJS);
    // Safari on an iPhone answers only for one that is on the page.
    document.body!.append(input);
    input.click();
    return chosen.future;
  }
}

final class _BrowserFile implements PhotoFile {
  const _BrowserFile(this._file);

  final File _file;

  @override
  Future<PreparedPhoto?> prepare() async {
    ImageBitmap? bitmap;
    try {
      bitmap = await window
          .createImageBitmap(
            _file,
            // The right way up, because the file will no longer say which is.
            ImageBitmapOptions(imageOrientation: 'from-image'),
          )
          .toDart;
      final photo = await _draw(bitmap, maxPhotoSide, maxPhotoBytes);
      final small = await _draw(bitmap, maxSmallPhotoSide, maxSmallPhotoBytes);
      return photo == null || small == null
          ? null
          : PreparedPhoto(photo: photo, small: small);
      // The browser throws its own types, for what is not a picture and when it
      // runs out of memory.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    } finally {
      bitmap?.close();
    }
  }

  /// [bitmap] as a JPEG file of at most [maxBytes], with at most [maxSide]
  /// pixels on its longer side. A new drawing has no place or date in it.
  static Future<Uint8List?> _draw(
    ImageBitmap bitmap,
    int maxSide,
    int maxBytes,
  ) async {
    final scale = min(1, maxSide / max(bitmap.width, bitmap.height));
    final width = max(1, (bitmap.width * scale).round());
    final height = max(1, (bitmap.height * scale).round());
    final canvas = HTMLCanvasElement()
      ..width = width
      ..height = height;
    final context = canvas.getContext('2d') as CanvasRenderingContext2D?;
    if (context == null) {
      return null;
    }
    context
      // JPEG has no transparency, and would show it black.
      ..fillStyle = 'white'.toJS
      ..fillRect(0, 0, width, height)
      ..imageSmoothingQuality = 'high'
      ..drawImage(bitmap, 0, 0, width, height);
    for (final quality in const [0.82, 0.65, 0.45, 0.25]) {
      final blob = Completer<Blob?>();
      void keep(Blob? file) => blob.complete(file);
      canvas.toBlob(keep.toJS, 'image/jpeg', quality.toJS);
      final file = await blob.future;
      if (file == null) {
        return null;
      }
      if (file.size <= maxBytes) {
        return (await file.arrayBuffer().toDart).toDart.asUint8List();
      }
    }
    return null;
  }
}

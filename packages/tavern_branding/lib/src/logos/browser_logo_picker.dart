import 'dart:async';
import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:tavern_core/tavern_core.dart';
import 'package:web/web.dart';

import 'logo_picker.dart';

/// Opens the browser's window for files.
final class BrowserLogoPicker implements LogoPicker {
  /// Creates the picker.
  const BrowserLogoPicker();

  @override
  Future<LogoFile?> pick() {
    final input = HTMLInputElement()
      ..type = 'file'
      ..accept = 'image/*'
      ..hidden = true.toJS;
    final chosen = Completer<LogoFile?>();
    void finish(File? file) {
      if (!chosen.isCompleted) {
        chosen.complete(file == null ? null : _BrowserFile(file));
      }
      input.remove();
    }

    input
      ..onChange.listen((_) => finish(input.files?.item(0)))
      ..addEventListener('cancel', ((Event _) => finish(null)).toJS);
    // Safari on an iPhone answers only for one that is on the page.
    document.body!.append(input);
    input.click();
    return chosen.future;
  }
}

final class _BrowserFile implements LogoFile {
  const _BrowserFile(this._file);

  final File _file;

  @override
  Future<Uint8List?> prepare() async {
    final url = URL.createObjectURL(_file);
    try {
      // Unlike createImageBitmap, an image element also reads SVG, which many
      // logos are. No script in it runs there.
      final image = HTMLImageElement()..src = url;
      await image.decode().toDart;
      // It is as sharp in any size.
      final isVector = _file.type == 'image/svg+xml';
      final (width, height) = (image.naturalWidth, image.naturalHeight);
      if (width == 0 || height == 0) {
        // Some browsers draw nothing of an SVG file that does not say its size.
        return null;
      }
      final fit = maxLogoSide / max(width, height);
      // Few logos need more than one try, and the last one always fits: it has
      // 4 bytes for each pixel before it is compressed.
      for (final part in const [1, 0.75, 0.5, 0.45]) {
        final scale = (isVector ? fit : min(1, fit)) * part;
        final logo = await _draw(
          image,
          max(1, (width * scale).round()),
          max(1, (height * scale).round()),
        );
        if (logo == null || logo.length <= maxLogoBytes) {
          return logo;
        }
      }
      return null;
      // The browser throws its own types, for what is not a picture and when it
      // runs out of memory.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    } finally {
      URL.revokeObjectURL(url);
    }
  }

  /// [image] as a PNG file, which keeps what is transparent. A new drawing has
  /// nothing else of the file in it.
  static Future<Uint8List?> _draw(
    HTMLImageElement image,
    int width,
    int height,
  ) async {
    final canvas = HTMLCanvasElement()
      ..width = width
      ..height = height;
    final context = canvas.getContext('2d') as CanvasRenderingContext2D?;
    if (context == null) {
      return null;
    }
    context
      ..imageSmoothingQuality = 'high'
      ..drawImage(image, 0, 0, width, height);
    final blob = Completer<Blob?>();
    void keep(Blob? file) => blob.complete(file);
    canvas.toBlob(keep.toJS, 'image/png');
    final file = await blob.future;
    return file == null
        ? null
        : (await file.arrayBuffer().toDart).toDart.asUint8List();
  }
}

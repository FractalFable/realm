import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// The picture in the file [bytes] with no side longer than [longest], or
/// `null` for what is no picture. Whoever gets it disposes of it.
Future<ui.Image?> openPicture(Uint8List bytes, {required int longest}) async {
  ui.Codec? codec;
  try {
    codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        final scale = math.min(1, longest / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    return (await codec.getNextFrame()).image;
    // Flutter throws its own types for what is no picture.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
  }
}

/// Four bytes for each pixel of [picture].
Future<Uint8List?> pixelsOf(ui.Image picture) async {
  final data = await picture.toByteData(format: .rawStraightRgba);
  return data == null ? null : Uint8List.sublistView(data);
}

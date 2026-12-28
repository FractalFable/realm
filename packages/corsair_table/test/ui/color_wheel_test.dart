import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/src/ui/color_wheel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('each color has the place that it has on printed cards', (
    tester,
  ) async {
    /// The middle of each part, in the order of the colors.
    const places = [
      Offset(65, 24),
      Offset(80, 50),
      Offset(65, 76),
      Offset(35, 76),
      Offset(20, 50),
      Offset(35, 24),
    ];
    Future<List<int>> partsOf(Set<CardColor> colors) async {
      final recorder = ui.PictureRecorder();
      ColorWheelPainter(colors: colors)
          .paint(Canvas(recorder), const Size.square(100));
      final image = await recorder.endRecording().toImage(100, 100);
      final bytes = (await image.toByteData())!;
      image.dispose();
      return [
        for (final Offset(:dx, :dy) in places)
          bytes.getUint32((dy.toInt() * 100 + dx.toInt()) * 4),
      ];
    }

    await tester.runAsync(() async {
      final dark = await partsOf(const {});
      expect(dark.toSet(), hasLength(1));
      for (final color in CardColor.values) {
        final parts = await partsOf({color});
        for (final (index, part) in parts.indexed) {
          expect(part == dark.first, index != color.index, reason: color.name);
        }
      }
      final two = await partsOf(const {.purple, .yellow});
      expect(
        [for (final part in two) part != dark.first],
        [false, false, false, true, false, true],
      );
    });
  });
}

import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/src/ui/card_sparks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(114, 159);

  /// The picture at [time] of the beat, as red, green, blue, and alpha.
  Future<List<int>> paint(
    WidgetTester tester,
    List<CardColor> colors,
    double time,
  ) async {
    final recorder = ui.PictureRecorder();
    CardSparksPainter(
      pulse: AlwaysStoppedAnimation(time),
      colors: colors,
    ).paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    return (await tester.runAsync(() async {
      final image = await picture.toImage(114, 159);
      final data = await image.toByteData();
      image.dispose();
      picture.dispose();
      return data!.buffer.asUint8List();
    }))!;
  }

  int alphaOf(List<int> pixels) {
    var sum = 0;
    for (var i = 3; i < pixels.length; i += 4) {
      sum += pixels[i];
    }
    return sum;
  }

  testWidgets('each color has something of its own, and rests', (tester) async {
    final seen = <List<int>>[];
    for (final colors in [
      for (final color in CardColor.values) [color],
      [CardColor.green, CardColor.blue],
    ]) {
      final pixels = await paint(tester, colors, 0.5);
      expect(alphaOf(pixels), greaterThan(20000), reason: '$colors');
      expect(seen, everyElement(isNot(pixels)), reason: '$colors');
      seen.add(pixels);
      for (final end in [0.0, 1.0]) {
        expect(alphaOf(await paint(tester, colors, end)), 0);
      }
    }
    // A card without a color still has some.
    expect(alphaOf(await paint(tester, [], 0.5)), greaterThan(20000));
  });
}

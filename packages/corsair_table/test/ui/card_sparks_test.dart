import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_sparks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  const size = Size(114, 159);

  /// The picture at [time] of the beat, as red, green, blue, and alpha.
  Future<List<int>> paint(
    WidgetTester tester,
    SparkStyle style,
    List<CardColor> colors,
    double time,
  ) async {
    final recorder = ui.PictureRecorder();
    CardSparksPainter(
      style: style,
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

  for (final style in SparkStyle.values) {
    testWidgets('each color looks different with ${style.name}, and rests', (
      tester,
    ) async {
      final seen = <List<int>>[];
      for (final colors in [
        for (final color in CardColor.values) [color],
        [CardColor.green, CardColor.blue],
      ]) {
        final pixels = await paint(tester, style, colors, 0.5);
        expect(alphaOf(pixels), greaterThan(20000), reason: '$colors');
        expect(seen, everyElement(isNot(pixels)), reason: '$colors');
        seen.add(pixels);
        for (final end in [0.0, 1.0]) {
          expect(alphaOf(await paint(tester, style, colors, end)), 0);
        }
      }
      // A card without a color still has some.
      expect(alphaOf(await paint(tester, style, [], 0.5)), greaterThan(20000));
    });
  }

  testWidgets('they are those that the player chose', (tester) async {
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook(sparks: .magic);
    addTearDown(looks.dispose);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: const CardSparks(colors: [.red]),
      ),
    );
    CardSparksPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.byKey(const ValueKey('corsair_card_sparks')),
                )
                .painter!
            as CardSparksPainter;
    expect(painter().style, SparkStyle.magic);
    looks.look = const PlayerLook(sparks: .ribbons);
    await tester.pump();
    expect(painter().style, SparkStyle.ribbons);
  });
}

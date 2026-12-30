import 'dart:ui' as ui;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// The colors from the middle to the right edge of the picture of [treasure].
Future<List<Color>> _colorsOf(Treasure treasure) async {
  const size = 100;
  final recorder = ui.PictureRecorder();
  TreasurePainter(treasure).paint(Canvas(recorder), const Size.square(100));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final bytes = (await image.toByteData())!;
  image.dispose();
  picture.dispose();
  return [
    for (var x = size ~/ 2; x < size; x++)
      () {
        final rgba = bytes.getUint32((size ~/ 2 * size + x) * 4);
        return Color((rgba >> 8) | ((rgba & 0xFF) << 24));
      }(),
  ];
}

void main() {
  const red = Color(0xFFFF0000);
  Treasure square({bool isRare = false}) => Treasure(
    id: 'square',
    name: 'Square',
    text: 'Red.',
    isRare: isRare,
    picture: [.written(0xFFFF0000, 'M-.6 -.6L.6 -.6L.6 .6L-.6 .6Z')],
  );

  testWidgets('has a dark and a light edge, which is golden if it is rare', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final (isRare, edge) in const [
        (false, Color(0xFFFFFFFF)),
        (true, Color(0xFFF2B632)),
      ]) {
        final colors = await _colorsOf(square(isRare: isRare));
        final order = [
          for (final color in colors)
            if (color == red ||
                color == edge ||
                color == const Color(0xFF2B2530))
              color,
        ];
        expect(order.first, red);
        expect(order, contains(const Color(0xFF2B2530)));
        expect(order.last, edge);
        expect(colors.last.a, 0);
      }
    });
    expect(
      TreasurePainter(square()).shouldRepaint(TreasurePainter(square())),
      isTrue,
    );
    final same = square();
    expect(TreasurePainter(same).shouldRepaint(TreasurePainter(same)), isFalse);
  });

  for (final brightness in Brightness.values) {
    testWidgets('is as large as asked, also without a picture, $brightness', (
      tester,
    ) async {
      const plain = Treasure(id: 'plain', name: 'Plain', text: 'Nothing.');
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: brightness == .light ? 0xFF6B2D5C : 0xFF2D6B5C,
          ),
          brightness: brightness,
          home: Center(
            child: Row(
              mainAxisSize: .min,
              children: [
                TreasurePicture(square(), size: 40),
                TreasurePicture(square(), size: 40, isOn: false),
                const TreasurePicture(plain, size: 40),
              ],
            ),
          ),
        ),
      );
      final pictures = find.byType(TreasurePicture);
      for (var i = 0; i < 3; i++) {
        expect(tester.getSize(pictures.at(i)), const Size.square(40));
      }
      expect(find.byIcon(RealmIcons.package), findsOneWidget);
    });
  }
}

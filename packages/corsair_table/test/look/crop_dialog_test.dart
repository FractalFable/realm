import 'dart:ui' as ui;

import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/look/crop_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_crop_$name'));

void main() {
  setUpAll(loadRealmFonts);

  late PlayerLooks looks;
  PictureCrop crop() => looks.cropOf('sea');

  Future<Uint8List> png() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF336699), .src);
    final image = await recorder.endRecording().toImage(400, 400);
    return Uint8List.sublistView((await image.toByteData(format: .png))!);
  }

  Future<void> open(
    WidgetTester tester, {
    LookKind kind = .sleeve,
    Size size = const Size(1280, 800),
    double textScale = 1,
    Brightness brightness = .light,
    Uint8List? bytes,
  }) async {
    looks = PlayerLooks(MemoryAppStorage(), files: FakePictureFiles());
    addTearDown(looks.dispose);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final file = bytes ?? (await tester.runAsync(png))!;
    await looks.add(file, kind, id: 'sea');
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF1565C0),
        brightness: brightness,
        home: Builder(
          builder: (context) => RealmButton(
            onPressed: () async {
              final next = await showCropDialog(
                context,
                image: looks.imageOf('sea'),
                shape: kind == .sleeve ? 63 / 88 : size.width / 300,
                crop: crop(),
              );
              if (next != null) looks.crop('sea', next);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    // Pictures are decoded outside of the time of the test.
    for (var i = 0; i < 100 && _key('zoom').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('a drag moves the picture, and only Done keeps it', (
    tester,
  ) async {
    await open(tester);
    await tester.drag(_key('area'), const Offset(60, 0));
    await tester.pumpAndSettle();
    await tap(tester, 'cancel');
    expect(crop(), const PictureCrop());

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.drag(_key('area'), const Offset(60, 0));
    await tester.pumpAndSettle();
    await tap(tester, 'done');
    expect(crop().x, lessThan(0.45));
    // It is as high as its place.
    expect(crop().y, 0.5);
    expect(crop().zoom, 1);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // Farther than the picture goes, and back again at once.
    await tester.drag(_key('area'), const Offset(500, 0));
    await tester.drag(_key('area'), const Offset(-20, 0));
    await tester.pumpAndSettle();
    await tap(tester, 'done');
    const least = 63 / 88 / 2;
    expect(crop().x, greaterThan(least + 0.01));
    expect(crop().x, lessThan(least + 0.1));
  });

  testWidgets('a wheel and two fingers zoom', (tester) async {
    await open(tester);
    final center = tester.getCenter(_key('area'));
    final mouse = TestPointer(7, .mouse);
    await tester.sendEventToBinding(mouse.hover(center));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -200)));
    await tester.pumpAndSettle();
    await tap(tester, 'done');
    final wheel = crop().zoom;
    expect(wheel, greaterThan(1.3));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final one = await tester.startGesture(center - const Offset(20, 0));
    final two = await tester.startGesture(center + const Offset(20, 0));
    await one.moveBy(const Offset(-20, 0));
    await two.moveBy(const Offset(20, 0));
    await one.up();
    await two.up();
    await tester.pumpAndSettle();
    await tap(tester, 'done');
    expect(crop().zoom, greaterThan(wheel * 1.5));
    expect(crop().zoom, lessThanOrEqualTo(PictureCrop.maxZoom));
  });

  testWidgets('works with the keyboard alone', (tester) async {
    await open(tester, kind: .mat);
    Future<void> press(String name, LogicalKeyboardKey key) async {
      Focus.of(
        tester.element(
          find.descendant(
            of: _key(name),
            matching: find.byType(GestureDetector),
          ),
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    // As wide as its place, so only up and down are left.
    expect(tester.widget<RealmSlider>(_key('x')).onChanged, isNull);
    await press('y', .home);
    await press('zoom', .arrowRight);
    await press('x', .end);
    await tap(tester, 'done');
    expect(crop().zoom, greaterThan(1));
    expect(crop().x, greaterThan(0.5));
    expect(crop().y, lessThan(0.5));
  });

  testWidgets('a damaged picture can only be left', (tester) async {
    await open(tester, bytes: Uint8List.fromList([1, 2, 3]));
    expect(find.textContaining('This is not a picture'), findsOneWidget);
    await tap(tester, 'cancel');
    expect(find.byKey(const ValueKey('corsair_crop')), findsNothing);
  });

  for (final (size, textScale, brightness) in const [
    (Size(1920, 1080), 1.0, Brightness.dark),
    (Size(390, 844), 1.0, Brightness.light),
    (Size(320, 568), 2.0, Brightness.light),
    (Size(844, 390), 1.0, Brightness.dark),
  ]) {
    testWidgets('fits on $size with text x$textScale', (tester) async {
      for (final kind in LookKind.values) {
        await open(
          tester,
          kind: kind,
          size: size,
          textScale: textScale,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(_key('area'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tap(tester, 'done');
      }
    });
  }
}

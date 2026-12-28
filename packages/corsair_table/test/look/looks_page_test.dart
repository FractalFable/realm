import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/look/design_paint.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey('corsair_look_$name'));

void main() {
  setUpAll(loadRealmFonts);

  late PlayerLooks looks;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    Brightness brightness = .light,
    int color = 0xFF1565C0,
  }) async {
    looks = PlayerLooks(MemoryAppStorage());
    addTearDown(looks.dispose);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example',
          branding: AppBranding(name: 'Example', primaryColorArgb: color),
          brightness: brightness,
          home: Builder(
            builder: (context) => Center(
              child: RealmButton(
                onPressed: () => showLooksPage(context, looks),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('each side gets its own playmat and sleeves', (tester) async {
    await open(tester);
    await tap(tester, 'mat_waves');
    await tap(tester, 'mat_color_crimson');
    await tap(tester, 'sleeve_stars');
    await tap(tester, 'theirs');
    // The other side is still as it comes.
    expect(_key('mat_color_crimson'), findsNothing);
    await tap(tester, 'sleeve_rays');
    expect(
      looks.look,
      const PlayerLook(
        mine: SideLook(
          mat: DrawnDesign(.waves, .crimson),
          sleeve: DrawnDesign(.stars, .ocean),
        ),
        theirs: SideLook(sleeve: DrawnDesign(.rays, .ocean)),
      ),
    );
    await tap(tester, 'one_mat');
    expect(_key('mat_waves'), findsNothing);
    expect(find.textContaining('covers the whole table.'), findsOneWidget);
    await tap(tester, 'mine');
    await tap(tester, 'mat_default');
    await tap(tester, 'sleeve_default');
    expect(looks.look.mine, const SideLook());
  });

  testWidgets('every design can be drawn at any size', (tester) async {
    for (final size in const [Size(7, 10), Size(1600, 360), Size(390, 280)]) {
      for (final pattern in LookPattern.values) {
        for (final kind in LookKind.values) {
          await tester.pumpWidget(
            Center(
              child: SizedBox.fromSize(
                size: size,
                child: DesignPaint(
                  design: DrawnDesign(pattern, .teal),
                  kind: kind,
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull, reason: '$pattern $size');
        }
      }
    }
  });

  for (final (size, textScale, brightness, color) in const [
    (Size(1920, 1080), 1.0, Brightness.dark, 0xFF6B2D5C),
    (Size(390, 844), 1.0, Brightness.light, 0xFF1565C0),
    (Size(320, 568), 2.0, Brightness.dark, 0xFF1565C0),
    (Size(568, 320), 2.0, Brightness.light, 0xFF6B2D5C),
  ]) {
    testWidgets('can be used at $size, ${brightness.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        size: size,
        textScale: textScale,
        brightness: brightness,
        color: color,
      );
      await tap(tester, 'mat_scales');
      await tap(tester, 'sleeve_waves');
      // From the top, because the guidelines count what is scrolled away by half.
      Scrollable.of(tester.element(_key('mine'))).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      semantics.dispose();
    });
  }
}

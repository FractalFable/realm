import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_gallery/src/gallery.dart';
import 'package:realm_ui/realm_ui.dart';

Future<void> pump(
  WidgetTester tester, {
  Brightness brightness = .light,
  int brand = 0,
  Size size = const Size(390, 4800),
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(Gallery(brightness: brightness, brand: brand));
  // Not `pumpAndSettle`, because something always moves here.
  await tester.pump(const Duration(seconds: 1));
}

Future<void> expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

void main() {
  for (final brightness in Brightness.values) {
    for (final (brand, (name, _)) in brands.indexed) {
      testWidgets('is accessible for $name, ${brightness.name}', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, brightness: brightness, brand: brand);
        await expectAccessible(tester);
        semantics.dispose();
      });
    }
  }

  for (final width in const [320.0, 1280.0]) {
    testWidgets('has room for large text at $width', (tester) async {
      await pump(tester, size: Size(width, 9000), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('changes what is chosen', (tester) async {
    await pump(tester);
    final celery = find.widgetWithText(RealmChip, 'Celery');
    expect(tester.widget<RealmChip>(celery).selected, isFalse);
    await tester.tap(celery);
    await tester.tap(find.text('Month'));
    await tester.tap(find.byType(RealmSwitch));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<RealmChip>(celery).selected, isTrue);
    expect(
      tester
          .widget<RealmSegments<int>>(find.byType(RealmSegments<int>))
          .selected,
      30,
    );
    expect(find.text('The switch is off'), findsOneWidget);
  });
}

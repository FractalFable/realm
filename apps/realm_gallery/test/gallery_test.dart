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
  RealmFinish finish = .leaf,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    Gallery(
      key: ValueKey(finish),
      brightness: brightness,
      brand: brand,
      finish: finish,
    ),
  );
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
    for (final finish in RealmFinish.values) {
      for (final (brand, (name, _)) in brands.indexed) {
        testWidgets('is accessible for $name, $finish, ${brightness.name}', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          await pump(
            tester,
            brightness: brightness,
            brand: brand,
            finish: finish,
          );
          await expectAccessible(tester);
          semantics.dispose();
        });
      }
    }

    testWidgets('is accessible on a wide screen, ${brightness.name}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, brightness: brightness, size: const Size(1280, 4800));
      await expectAccessible(tester);
      semantics.dispose();
    });

    for (final (opener, closer) in [
      (find.text('Dialog'), find.text('Let it sleep')),
      (find.text('Sheet'), find.text('Close')),
      (find.byKey(const ValueKey('gallery_day')), find.text('Choose')),
      (find.byTooltip('What to do'), find.text('Edit')),
    ]) {
      testWidgets('opens ${opener.describeMatch(.one)}, ${brightness.name}', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, brightness: brightness);
        await tester.tap(opener);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await expectAccessible(tester);
        await tester.tap(closer);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await expectAccessible(tester); // Maybe with a toast.
        semantics.dispose();

        await pump(
          tester,
          brightness: brightness,
          size: const Size(320, 9000),
          textScale: 2,
        );
        await tester.tap(opener);
        await tester.pump();
        tester.view.physicalSize = const Size(320, 480);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final width in const [320.0, 1280.0]) {
    for (final finish in RealmFinish.values) {
      testWidgets('has room for large text at $width, $finish', (tester) async {
        await pump(
          tester,
          size: Size(width, 9000),
          textScale: 2,
          finish: finish,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('changes what is chosen', (tester) async {
    await pump(tester);
    final celery = find.widgetWithText(RealmChip, 'Celery');
    expect(tester.widget<RealmChip>(celery).selected, isFalse);
    await tester.tap(celery);
    await tester.tap(find.text('Month'));
    await tester.tap(find.text('Large'));
    await tester.tap(find.text('Mint'));
    await tester.tap(find.text('Events'));
    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<RealmChip>(celery).selected, isTrue);
    expect(
      tester
          .widget<RealmSegments<int>>(find.byType(RealmSegments<int>))
          .selected,
      30,
    );
    expect(
      tester
          .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
          .groupValue,
      'Large',
    );
    expect(
      tester.widget<RealmCheckTile>(find.byType(RealmCheckTile)).value,
      isFalse,
    );
    expect(find.text('The switch is off'), findsOneWidget);
    expect(find.text('Here it is'), findsOneWidget);
  });
}

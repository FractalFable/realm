import 'package:corsair_backup/corsair_backup.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import '../example_part.dart';

/// With the real letters, because those of tests are far too wide to say what
/// fits.
Future<void> _loadFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
}

Finder _key(String name) => find.byKey(ValueKey('corsair_backup_$name'));

void main() {
  setUpAll(_loadFonts);

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  for (final (size, textScale, brightness, color, canPick) in const [
    (Size(390, 844), 1.0, Brightness.light, 0xFF1565C0, true),
    (Size(1280, 800), 1.0, Brightness.dark, 0xFF6B2D5C, false),
    (Size(320, 568), 2.0, Brightness.dark, 0xFF1565C0, true),
    (Size(568, 320), 2.0, Brightness.light, 0xFF6B2D5C, false),
  ]) {
    testWidgets('saves and restores at $size, ${brightness.name}', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final part = ExamplePart('one', {'a', 'b'});
      final files = FakeBackupFiles(canPick: canPick);
      var restored = 0;
      await tester.pumpWidget(
        RealmApp(
          title: 'Example',
          branding: AppBranding(name: 'Example', primaryColorArgb: color),
          brightness: brightness,
          home: Builder(
            builder: (context) => Center(
              child: RealmButton(
                onPressed: () => showBackupDialog(
                  context,
                  parts: [part],
                  files: files,
                  onRestored: () => restored++,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      }

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('2 words of one'), findsOneWidget);
      await check();

      await tap(tester, 'save');
      expect(_key('saved'), findsOneWidget);
      await check();

      part.words = {};
      final file = files.files.single;
      if (canPick) {
        files.picked = file;
        await tap(tester, 'pick');
      } else {
        await tap(tester, 'file_${file.name}');
      }
      expect(find.text('Restore This Backup?'), findsOneWidget);
      await check();
      expect(restored, 0);
      await tap(tester, 'restore');
      expect(find.text('Words of one are back.'), findsOneWidget);
      expect(part.words, {'a', 'b'});
      expect(restored, 1);
      await check();
      await tap(tester, 'done');
      expect(_key('dialog'), findsNothing);
      semantics.dispose();
    });
  }

  testWidgets('says when there is nothing to save, or a wrong file', (
    tester,
  ) async {
    await tester.pumpWidget(
      RealmApp(
        title: 'Example',
        branding: AppBranding(name: 'Example', primaryColorArgb: 0xFF1565C0),
        home: Builder(
          builder: (context) => RealmButton(
            onPressed: () => showBackupDialog(
              context,
              parts: [ExamplePart('one', {})],
              files: FakeBackupFiles()
                ..picked = const TextFile(name: 'x', text: 'x'),
              onRestored: () {},
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(_key('empty'), findsOneWidget);
    expect(_key('save'), findsNothing);
    await tap(tester, 'pick');
    expect(_key('problem'), findsOneWidget);
    await tap(tester, 'close');
    expect(_key('dialog'), findsNothing);
  });
}

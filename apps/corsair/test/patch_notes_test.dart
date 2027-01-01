import 'dart:convert';

import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/patch_notes.dart';
import 'package:corsair/src/updates/app_updates.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/testing.dart';

class _Updates extends AppUpdates {
  @override
  Future<bool> fetch() async => true;

  @override
  bool get mayRestartUnasked => false;

  @override
  Future<void> restart() async {}
}

class _Bundle(final Map<String, String> notes) extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(utf8.encode(jsonEncode(notes)));
}

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealmFonts);

  const before = {
    '2027-01-30_a': 'New: Dice.',
    '2027-01-31_a': 'Fixed: Energy is no longer lost.',
  };
  const after = {...before, '2027-01-31_b': 'New: A second die.'};
  late MemoryAppStorage storage;
  setUp(() => storage = MemoryAppStorage());

  Future<AppPatchNotes> load(Map<String, String> notes) async =>
      (await AppPatchNotes.load(_Bundle(notes), storage))!;

  test('the build puts the notes of the folder into the app', () async {
    final loaded = await AppPatchNotes.load(rootBundle, storage);
    expect(loaded?.version, matches(RegExp(r'^\d{4}\.\d+\.\d+(\.\d+)?$')));
  });

  test('the app also starts without notes', () async {
    expect(await AppPatchNotes.load(_Bundle({}), storage), isNull);
    expect(await AppPatchNotes.load(_Bundle({'a': 'b'}), storage), isNull);
  });

  test('only what came after the first start is new', () async {
    expect((await load(before)).hasNew, isFalse);
    final updated = await load(after);
    expect(updated.hasNew, isTrue);
    updated.markSeen();
    expect(updated.hasNew, isFalse);
    expect((await load(after)).hasNew, isFalse);

    // An older version can come back, such as after one that did not start.
    (await load(before)).markSeen();
    expect((await load(after)).hasNew, isFalse);
  });

  test('a long history is not new again once it is too long to keep', () async {
    final many = {for (var i = 100; i < 400; i++) '2027-01-01_n$i': 'New: $i.'};
    await load(many);
    expect((await load(many)).hasNew, isFalse);
    final more = await load({...many, '2027-01-02_a': 'New: More.'});
    expect(more.hasNew, isTrue);
  });

  Future<void> open(
    WidgetTester tester,
    AppPatchNotes? notes, {
    AppUpdates? updates,
    Size size = const Size(1280, 800),
    double textScale = 1,
    Brightness brightness = .light,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      AppPatchNotesScope(
        patchNotes: notes,
        child: AppUpdatesScope(
          updates: updates,
          child: CorsairApp(
            brightness: brightness,
            dependencies: CorsairDependencies.offline(
              catalogRepository: const FakeCatalogRepository(),
              storage: storage,
              branding: AppBranding(
                name: 'Example',
                primaryColorArgb: 0xFF1565C0,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  for (final (size, textScale, brightness) in [
    (const Size(1280, 800), 1.0, Brightness.light),
    (const Size(360, 740), 2.0, Brightness.dark),
  ]) {
    testWidgets('an update says what is new, $size', (tester) async {
      await load(before);
      await open(
        tester,
        await load(after),
        size: size,
        textScale: textScale,
        brightness: brightness,
      );
      expect(find.text('Updated to version 2027.1.31.2.'), findsOneWidget);
      await tap(tester, 'patch_notes_open');
      expect(_key('patch_notes_page'), findsOneWidget);
      expect(find.text('2027.1.31'), findsOneWidget);
      expect(find.text('A second die.'), findsOneWidget);
      await tap(tester, 'patch_notes_back');
      expect(_key('patch_notes_notice'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a player can dismiss it, and find it in the settings', (
    tester,
  ) async {
    await load(before);
    await open(tester, await load(after));
    await tap(tester, 'patch_notes_dismiss');
    expect(_key('patch_notes_notice'), findsNothing);

    await tap(tester, 'settings_button');
    expect(find.text('Version 2027.1.31.2'), findsOneWidget);
    await tap(tester, 'settings_patch_notes');
    expect(_key('patch_notes_page'), findsOneWidget);
  });

  testWidgets('the next version comes before what is new in this one', (
    tester,
  ) async {
    await load(before);
    final updates = _Updates();
    addTearDown(updates.dispose);
    await open(
      tester,
      await load(after),
      updates: updates,
      size: const Size(320, 568),
      textScale: 2,
    );
    expect(_key('update_notice'), findsOneWidget);
    expect(_key('patch_notes_notice'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new player gets no notice', (tester) async {
    await open(tester, await load(after));
    expect(_key('patch_notes_notice'), findsNothing);
  });
}

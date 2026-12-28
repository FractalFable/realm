import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_notes/grimoire_notes.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import 'test_store.dart';

void main() {
  final time = DateTime(2026, 12, 26, 14, 5);
  NoteDocument note(String id, String text) => NoteDocument(
    id: id,
    title: 'Note $id',
    createdAt: time,
    updatedAt: time,
    blocks: [RichTextBlock(id: 's1', text: text)],
  );

  for (final (name, size, scale, brightness, color) in const [
    ('a phone', Size(390, 844), 1.0, Brightness.light, 0xFF283593),
    ('a desktop', Size(1280, 800), 1.0, Brightness.dark, 0xFF2E7D32),
    ('a small phone', Size(320, 640), 1.0, Brightness.dark, 0xFF283593),
    ('large text', Size(844, 390), 2.0, Brightness.light, 0xFF2E7D32),
  ]) {
    testWidgets('exports what is on the screen, on $name', (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(size);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = TestStore([note('a', 'apples'), note('b', 'secret')])
        ..unreadableCount = 2
        ..isOffline = true;
      final cubit = GrimoireWorkspaceCubit(
        vaultStore: store,
        scriptRuntime: const SandboxedScriptRuntime(a2uiCatalogId: 'x'),
        now: () => time,
      );
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.moveToTrash('b');
      final saved = <String, Uint8List>{};
      var hasRoom = true;
      final branding = AppBranding(
        name: 'Example Grimoire',
        primaryColorArgb: color,
      );
      await tester.pumpWidget(
        BlocProvider.value(
          value: cubit,
          child: RealmApp(
            title: 'Example Realm',
            branding: branding,
            brightness: brightness,
            home: GrimoireWorkspaceScreen(
              bootstrap: AppBootstrap(branding: branding),
              saveFile: ({required name, required bytes, required type}) {
                expect(type, 'application/zip');
                if (hasRoom) {
                  saved[name] = bytes;
                }
                return hasRoom;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final export = find.byKey(const ValueKey('grimoire_export_button'));
      final confirm = find.byKey(const ValueKey('grimoire_export_confirm'));
      await tap(export);
      expect(find.textContaining('not encrypted'), findsOneWidget);
      expect(
        find.textContaining('2 notes cannot be read here, and will'),
        findsOneWidget,
      );
      expect(find.textContaining('from other devices may be'), findsOneWidget);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      for (final guideline in [
        textContrastGuideline,
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }
      await tap(find.text('Cancel'));
      expect(saved, isEmpty);

      cubit.updateBlock(RichTextBlock(id: 's1', text: 'typed just now'));
      await tap(export);
      await tap(confirm);
      expect(saved.keys, ['grimoire-notes-2026-12-26.zip']);
      final text = utf8.decode(saved.values.single, allowMalformed: true);
      expect(text, contains('typed just now'));
      expect(text, isNot(contains('secret')));
      expect(find.textContaining('Saved as grimoire-notes'), findsOneWidget);

      hasRoom = false;
      await tap(export);
      await tap(confirm);
      expect(find.textContaining('could not be saved'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10)); // The message goes.
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('saves nothing after the vault is locked', (tester) async {
    final cubit = GrimoireWorkspaceCubit(
      vaultStore: TestStore([note('a', 'apples')]),
      scriptRuntime: const SandboxedScriptRuntime(a2uiCatalogId: 'x'),
      now: () => time,
    );
    addTearDown(cubit.close);
    await cubit.load();
    final isLocked = ValueNotifier(false);
    addTearDown(isLocked.dispose);
    var saves = 0;
    final branding = AppBranding(
      name: 'Example Grimoire',
      primaryColorArgb: 0xFF283593,
    );
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: branding,
        home: ValueListenableBuilder(
          valueListenable: isLocked,
          builder: (context, value, _) => value
              ? const Text('Locked')
              : BlocProvider.value(
                  value: cubit,
                  child: GrimoireWorkspaceScreen(
                    bootstrap: AppBootstrap(branding: branding),
                    saveFile: ({required name, required bytes, required type}) {
                      saves++;
                      return true;
                    },
                  ),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final export = find.byKey(const ValueKey('grimoire_export_button'));
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    isLocked.value = true;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('grimoire_export_confirm')));
    await tester.pumpAndSettle();
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });
}

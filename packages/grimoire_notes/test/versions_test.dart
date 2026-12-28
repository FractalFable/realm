import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_notes/grimoire_notes.dart';
import 'package:grimoire_notes/src/ui/note_reader.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import 'test_store.dart';

void main() {
  const noConnection = VaultUnavailableException('No connection.');
  // Local, because the screen shows it so.
  final time = DateTime(2026, 12, 26, 14, 5);

  NoteDocument note(String id, String text, {int revision = 0}) => NoteDocument(
    id: id,
    title: 'Note $id at $revision',
    createdAt: time,
    updatedAt: time.add(Duration(hours: revision)),
    revision: revision,
    tags: {'tag$revision'},
    excludeFromCloudAi: revision == 2,
    blocks: [RichTextBlock(id: 's1', text: text)],
  );

  late TestStore store;
  late GrimoireWorkspaceCubit cubit;
  GrimoireWorkspaceReady ready() => cubit.state as GrimoireWorkspaceReady;
  String textOf(NoteDocument? note) =>
      (note!.blocks.first as RichTextBlock).text;
  final old = note('a', 'first').copyWith(
    blocks: [
      RichTextBlock(id: 's1', text: 'first'),
      NoteLinkBlock(id: 'l1', targetNoteId: 'b'),
      NoteLinkBlock(id: 'l2', targetNoteId: 'gone'),
    ],
  );

  setUp(() async {
    store = TestStore([note('a', 'third', revision: 2), note('b', 'other')])
      ..versions['a'] = {0: old, 1: note('a', 'second', revision: 1)};
    cubit = GrimoireWorkspaceCubit(
      vaultStore: store,
      scriptRuntime: const SandboxedScriptRuntime(a2uiCatalogId: 'x'),
      now: () => time,
    );
    addTearDown(cubit.close);
    await cubit.load(selectNoteId: 'a');
  });

  group('restoring', () {
    test('brings back the text, and keeps the one before', () async {
      cubit.updateBlock(RichTextBlock(id: 's1', text: 'typed just now'));
      expect(await cubit.restoreVersion(old), isTrue);
      final now = store.notes['a']!;
      expect(textOf(now), 'first');
      expect(now.title, 'Note a at 0');
      expect(now.tags, {'tag0'});
      expect(now.excludeFromCloudAi, isTrue, reason: 'no assistant gets it');
      expect(ready().activeNote, now);
      expect(ready().saving, NoteSaving.saved);
      expect(textOf(store.versions['a']![3]), 'typed just now');
    });

    test('changes nothing if the text of now cannot be kept', () async {
      store.versionFailure = noConnection;
      for (var i = 0; i < 2; i++) {
        expect(await cubit.restoreVersion(old), isFalse);
        expect(textOf(ready().activeNote), 'third');
        expect(
          ready().statusMessage,
          'The earlier version was not restored. No connection.',
        );
      }

      store
        ..versionFailure = null
        ..failure = noConnection;
      cubit.updateBlock(RichTextBlock(id: 's1', text: 'not sent'));
      expect(await cubit.restoreVersion(old), isFalse);
      expect(textOf(ready().activeNote), 'not sent');
      expect(ready().statusMessage, contains('not saved yet'));
    });

    test('changes nothing if what was typed last meets the text of another '
        'device', () async {
      cubit.updateBlock(RichTextBlock(id: 's1', text: 'mine'));
      store.changeElsewhere('a', 'theirs');
      expect(await cubit.restoreVersion(old), isFalse);
      expect(textOf(store.notes['a']), 'theirs');
      expect(textOf(ready().activeNote), 'mine');
      expect(ready().statusMessage, contains('Yours is in'));
    });

    test('leaves somebody alone who went on to another note', () async {
      final gate = Completer<void>();
      store.versionGate = gate.future;
      final restoring = cubit.restoreVersion(old);
      await pumpEventQueue();
      cubit.selectNote('b');
      gate.complete();
      expect(await restoring, isTrue);
      expect(ready().activeNote?.id, 'b');
      expect(textOf(store.notes['a']), 'first');
    });

    test('changes nothing if somebody types meanwhile', () async {
      final gate = Completer<void>();
      store.versionGate = gate.future;
      final restoring = cubit.restoreVersion(old);
      await pumpEventQueue();
      cubit.updateBlock(RichTextBlock(id: 's1', text: 'typed'));
      gate.complete();
      expect(await restoring, isFalse);
      expect(textOf(ready().activeNote), 'typed');
      expect(ready().statusMessage, contains('just changed'));
    });

    test('does not bring back a note that was deleted', () async {
      await cubit.moveToTrash('a');
      expect(await cubit.restoreVersion(old), isFalse);
      expect(ready().trash, hasLength(1));
    });

    test('keeps both texts if another device was faster', () async {
      final gate = Completer<void>();
      store.versionGate = gate.future;
      final restoring = cubit.restoreVersion(old);
      await pumpEventQueue();
      gate.complete();
      store.changeElsewhere('a', 'theirs');
      expect(await restoring, isFalse);
      expect(ready().statusMessage, contains('Yours is in'));
      expect(
        {for (final n in ready().notes) textOf(n)},
        {'theirs', 'first', 'other'},
      );
    });
  });

  group('looking', () {
    late NoteVersionsCubit versions;
    setUp(() {
      versions = cubit.versionsOf('a');
      addTearDown(versions.close);
    });
    NoteVersionsReady list() => versions.state as NoteVersionsReady;

    test('shows the version that was opened last, whatever comes '
        'first', () async {
      await versions.load();
      expect(list().versions.map((v) => v.revision), [1, 0]);
      final gate = Completer<void>();
      store.versionGate = gate.future;
      final first = versions.toggle(1);
      store.versionGate = null;
      await versions.toggle(0);
      gate.complete();
      await first;
      expect(textOf((list().open! as VersionOpened).note), 'first');
      await versions.toggle(0);
      expect(list().open, isNull);
    });

    test('says what is wrong, and tries again', () async {
      store.versionFailure = noConnection;
      await versions.load();
      expect(versions.state, isA<NoteVersionsFailure>());
      store.versionFailure = null;
      await versions.load();
      store.versionFailure = noConnection;
      await versions.toggle(1);
      expect(list().open, isA<VersionNotOpened>());
      store.versionFailure = null;
      await versions.toggle(1);
      expect(list().open, isA<VersionOpened>());
      store.versions['a']!.remove(0);
      await versions.toggle(0);
      expect(
        (list().open! as VersionNotOpened).message,
        contains('not there any more'),
      );
    });

    test('only the last of two loads counts', () async {
      final gate = Completer<void>();
      store
        ..versionGate = gate.future
        ..versionFailure = noConnection;
      final first = versions.load();
      store.versionGate = null;
      final second = versions.load();
      await pumpEventQueue();
      store.versionFailure = null;
      await versions.load();
      await versions.toggle(0);
      store.versionFailure = noConnection;
      gate.complete();
      await Future.wait([first, second]);
      expect(list().open, isA<VersionOpened>());
    });

    test('an answer after it was closed is dropped', () async {
      final gate = Completer<void>();
      store.versionGate = gate.future;
      final loading = versions.load();
      await versions.close();
      gate.complete();
      await loading;
      expect(versions.state, isA<NoteVersionsLoading>());
    });
  });

  for (final (name, size, scale, brightness, color) in const [
    ('a phone', Size(390, 844), 1.0, Brightness.light, 0xFF283593),
    ('a desktop', Size(1280, 800), 1.0, Brightness.dark, 0xFF2E7D32),
    ('a small phone', Size(320, 640), 1.0, Brightness.dark, 0xFF283593),
    ('large text', Size(844, 390), 2.0, Brightness.light, 0xFF2E7D32),
  ]) {
    testWidgets('opens and restores a version on $name', (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(size);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder byKey(String key) => find.byKey(ValueKey(key));
      Future<void> tap(String key) async {
        await tester.ensureVisible(byKey(key));
        await tester.pumpAndSettle();
        await tester.tap(byKey(key));
        await tester.pumpAndSettle();
      }

      await tap('grimoire_note_a');
      store.versionFailure = noConnection;
      await tap('grimoire_versions_button');
      expect(find.text('No connection.'), findsOneWidget);
      store.versionFailure = null;
      await tap('grimoire_versions_retry');
      expect(find.text('Dec 26, 2026, 14:05'), findsOneWidget);
      expect(find.text('Dec 26, 2026, 15:05'), findsOneWidget);
      await tap('grimoire_version_0');
      expect(find.text('first'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NoteReader),
          matching: find.text('Note b at 0'),
        ),
        findsOneWidget,
      );
      expect(find.text('Missing note'), findsOneWidget);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      for (final guideline in [
        textContrastGuideline,
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }
      await tap('grimoire_restore_version');
      expect(
        find.descendant(
          of: byKey('grimoire_text_s1'),
          matching: find.text('first'),
        ),
        findsOneWidget,
      );
      expect(textOf(store.notes['a']), 'first');

      // Another note has none.
      if (size.width < 900) {
        await tap('grimoire_all_notes_button');
      }
      await tap('grimoire_note_b');
      await tap('grimoire_versions_button');
      expect(find.textContaining('There are none yet'), findsOneWidget);
      await tap('grimoire_back_to_note');
      expect(byKey('grimoire_text_s1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10)); // The message goes.
      await tester.pumpAndSettle();
      semantics.dispose();
    });
  }
}

import 'dart:async';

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
  final time = DateTime.utc(2026, 12, 26, 12);

  NoteDocument note(String id, String text, {String? linksTo}) => NoteDocument(
    id: id,
    title: 'Note $id',
    createdAt: time,
    updatedAt: time,
    blocks: [
      RichTextBlock(id: 's1', text: text),
      if (linksTo != null) NoteLinkBlock(id: 'l1', targetNoteId: linksTo),
    ],
  );

  late TestStore store;
  late GrimoireWorkspaceCubit cubit;
  GrimoireWorkspaceReady ready() => cubit.state as GrimoireWorkspaceReady;
  Iterable<String> ids(List<NoteDocument> notes) => notes.map((n) => n.id);
  String textOf(NoteDocument note) => (note.blocks.first as RichTextBlock).text;

  setUp(() async {
    store = TestStore([note('a', 'apples', linksTo: 'b'), note('b', 'bread')]);
    var minutes = 0;
    cubit = GrimoireWorkspaceCubit(
      vaultStore: store,
      scriptRuntime: const SandboxedScriptRuntime(a2uiCatalogId: 'x'),
      now: () => time.add(Duration(minutes: ++minutes)),
    );
    addTearDown(cubit.close);
    await cubit.load();
  });

  test('a deleted note is only in the trash, until it comes back', () async {
    cubit.updateSearchQuery('apples');
    await cubit.moveToTrash('a');
    expect(ids(ready().notes), ['b']);
    expect(ids(ready().trash), ['a']);
    expect(ready().activeNote?.id, 'b');
    expect(ready().searchHits, isEmpty);
    expect(ready().activeBacklinks, isEmpty);
    expect(ready().saving, NoteSaving.saved);
    expect(store.notes['a']!.isInTrash, isTrue);
    cubit.selectNote('a');
    expect(ready().statusMessage, contains('in the trash'));
    expect(ready().activeNote?.id, 'b');

    await cubit.moveToTrash('b');
    expect(ids(ready().trash), ['b', 'a'], reason: 'the last one first');
    expect(ready().activeNote, isNull);

    // Also after the page was loaded again.
    await cubit.load();
    expect(ids(ready().trash), ['b', 'a']);
    expect(ready().notes, isEmpty);

    await cubit.restoreNote('a');
    expect(ids(ready().notes), ['a']);
    expect(ready().activeNote?.id, 'a');
    expect(textOf(store.notes['a']!), 'apples');
    expect(store.notes['a']!.isInTrash, isFalse);
  });

  test('what was typed last goes to the trash too', () async {
    cubit.updateBlock(RichTextBlock(id: 's1', text: 'apples and pears'));
    await cubit.moveToTrash('a');
    expect(textOf(store.notes['a']!), 'apples and pears');
    expect(store.notes['a']!.isInTrash, isTrue);
  });

  test('a note goes to the trash during a save, and back', () async {
    final gate = Completer<void>();
    store.gate = gate.future;
    cubit.updateBlock(RichTextBlock(id: 's1', text: 'pears'));
    final saving = cubit.flush();
    final deleting = cubit.moveToTrash('a');
    expect(ids(ready().trash), ['a']);
    final restoring = cubit.restoreNote('a');
    gate.complete();
    await Future.wait([saving, deleting, restoring]);
    expect(ids(ready().notes), contains('a'));
    expect(textOf(store.notes['a']!), 'pears');
    expect(store.notes['a']!.isInTrash, isFalse);
  });

  test('works without a connection', () async {
    store.failure = const VaultUnavailableException('No connection.');
    await cubit.moveToTrash('a');
    expect(ids(ready().trash), ['a']);
    expect(ready().saving, NoteSaving.unsent);
    expect(store.unsent['a']!.isInTrash, isTrue);
  });

  test('a note that another device changed meanwhile stays', () async {
    store.changeElsewhere('a', 'theirs');
    await cubit.moveToTrash('a');
    expect(textOf(ready().notes.singleWhere((n) => n.id == 'a')), 'theirs');
    expect(textOf(ready().trash.single), 'apples');
    expect(ready().statusMessage, contains('still here'));
    expect(ready().activeNote?.isInTrash, isFalse);
  });

  test('text for a note that another device deleted is kept', () async {
    store.changeElsewhere('a', 'theirs');
    store.notes['a'] = store.notes['a']!.movedToTrash(time);
    cubit.updateBlock(RichTextBlock(id: 's1', text: 'mine'));
    await cubit.flush();
    expect(textOf(ready().activeNote!), 'mine');
    expect(ready().activeNote!.isInTrash, isFalse);
    expect(ids(ready().trash), ['a']);
    expect(ready().statusMessage, contains('Your text is kept in'));
  });

  test('deletes for good only what is still in the trash', () async {
    await cubit.moveToTrash('a');
    await cubit.moveToTrash('b');
    final seen = ids(ready().trash).toList();
    await cubit.restoreNote('b');
    await cubit.deleteForGood(seen);
    expect(store.notes.keys, ['b']);
    expect(ready().trash, isEmpty);
    expect(ids(ready().notes), ['b']);
  });

  test('a note that another device brought back is not deleted, also if the '
      'screen does not show that yet', () async {
    await cubit.moveToTrash('a');
    final trashed = store.notes['a']!;
    store.notes['a'] = trashed.restored().copyWith(
      revision: trashed.revision + 1,
    );
    await cubit.deleteForGood(['a']);
    expect(store.notes['a']!.isInTrash, isFalse);
    expect(ids(ready().notes), contains('a'));
    expect(ready().trash, isEmpty);
    expect(ready().statusMessage, contains('Look at it again'));
  });

  test('nothing comes back while it is being deleted for good', () async {
    await cubit.moveToTrash('a');
    final gate = Completer<void>();
    store.deleteGate = gate.future;
    final deleting = cubit.deleteForGood(['a']);
    await cubit.restoreNote('a');
    expect(ids(ready().trash), ['a'], reason: 'it would only seem to be back');
    gate.complete();
    await deleting;
    expect(ready().trash, isEmpty);
    expect(ids(ready().notes), ['b']);

    // If that fails, it can.
    await cubit.moveToTrash('b');
    store.deleteFailure = const VaultUnavailableException('No connection.');
    await cubit.deleteForGood(['b']);
    await cubit.restoreNote('b');
    expect(ids(ready().notes), ['b']);
  });

  test('stops at the first note that cannot be deleted for good', () async {
    await cubit.moveToTrash('a');
    await cubit.moveToTrash('b');
    store.deleteFailure = const VaultUnavailableException('No connection.');
    await cubit.deleteForGood(['a', 'b']);
    expect(ready().trash, hasLength(2));
    expect(ready().statusMessage, contains('still here'));
  });

  for (final (name, size, scale, brightness, color) in const [
    ('a phone', Size(390, 844), 1.0, Brightness.light, 0xFF283593),
    ('a desktop', Size(1280, 800), 1.0, Brightness.dark, 0xFF2E7D32),
    ('a small phone', Size(320, 640), 1.0, Brightness.dark, 0xFF283593),
    ('large text', Size(844, 390), 2.0, Brightness.light, 0xFF2E7D32),
  ]) {
    testWidgets('deletes, reads, restores and empties on $name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(size);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        BlocProvider.value(
          value: cubit,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Grimoire',
              primaryColorArgb: color,
            ),
            brightness: brightness,
            home: GrimoireWorkspaceScreen(
              bootstrap: AppBootstrap(
                branding: AppBranding(
                  name: 'Example Grimoire',
                  primaryColorArgb: color,
                ),
              ),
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

      Future<void> delete(String id) async {
        await tap('grimoire_note_$id');
        await tap('grimoire_delete_note_button');
      }

      expect(byKey('grimoire_trash_button'), findsNothing);
      await delete('a');
      expect(byKey('grimoire_note_a'), findsNothing);
      await tester.pump(const Duration(seconds: 10)); // The message goes.
      await tester.pumpAndSettle();
      await tap('grimoire_trash_button');
      expect(find.text('apples'), findsNothing);
      await tap('grimoire_trashed_a');
      expect(find.text('apples'), findsOneWidget);
      expect(find.textContaining('Deleted Dec 26, 2026'), findsOneWidget);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      if (size.width < 900) {
        // Whole, because half a button is too small for the guidelines.
        await tester.ensureVisible(byKey('grimoire_all_notes_button'));
        await tester.pumpAndSettle();
      }
      for (final guideline in [
        textContrastGuideline,
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }

      await tap('grimoire_restore_note');
      expect(find.text('The trash is empty.'), findsOneWidget);
      if (size.width < 900) {
        await tap('grimoire_all_notes_button');
      }
      expect(byKey('grimoire_note_a'), findsOneWidget);

      await delete('a');
      await delete('b');
      await tap('grimoire_trash_button');
      await tap('grimoire_empty_trash');
      expect(find.text('Delete 2 notes for good?'), findsOneWidget);
      await tap('grimoire_delete_for_good_confirm');
      expect(find.text('The trash is empty.'), findsOneWidget);
      expect(store.notes, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      semantics.dispose();
    });
  }
}

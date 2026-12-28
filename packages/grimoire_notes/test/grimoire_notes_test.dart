import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_notes/grimoire_notes.dart';
import 'package:realm_a2ui/realm_a2ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'test_store.dart';

void main() {
  final sampleTime = DateTime.utc(2026, 11, 22, 12);

  List<NoteDocument> buildSampleNotes() => [
    NoteDocument(
      id: 'vault-overview',
      title: 'Vault Architecture',
      createdAt: sampleTime,
      updatedAt: sampleTime.add(const Duration(minutes: 2)),
      excludeFromCloudAi: true,
      tags: const {'e2ee', 'rag'},
      blocks: [
        RichTextBlock(
          id: 'b1',
          text: 'End-to-End Encrypted Knowledge Base',
          style: .heading2,
        ),
        RichTextBlock(
          id: 'b1-check',
          text: 'Audit AAD cipher bindings',
          style: .checklist,
          checked: false,
        ),
        NoteLinkBlock(
          id: 'b2',
          targetNoteId: 'script-playground',
          alias: 'Interactive Script Guide',
        ),
        WebEmbedBlock(
          id: 'b3',
          url: Uri(scheme: 'https', host: 'example.com', path: '/spec'),
          title: 'Reference Spec',
        ),
        ScriptBlock(
          id: 'b4',
          title: 'Summarize Linked Notes',
          source: 'return { linkedCount: 1 };',
          grantedPermissions: const {
            ScriptPermission.readCurrentNote,
            ScriptPermission.emitA2ui,
          },
        ),
        A2uiBlock(
          id: 'b5',
          surfaceId: 'main',
          prompt: 'Local RAG A2UI Surface Ready',
        ),
      ],
    ),
    NoteDocument(
      id: 'script-playground',
      title: 'Interactive Script Guide',
      createdAt: sampleTime,
      updatedAt: sampleTime.add(const Duration(minutes: 1)),
      tags: const {'scripts'},
      blocks: [
        RichTextBlock(
          id: 's1',
          text: 'Sandboxed JS runs locally with explicit capability grants.',
        ),
        NoteLinkBlock(
          id: 's2',
          targetNoteId: 'vault-overview',
          alias: 'Back to Vault Architecture',
        ),
      ],
    ),
  ];

  GrimoireWorkspaceCubit createCubit({LocalVaultStore? store}) =>
      GrimoireWorkspaceCubit(
        vaultStore:
            store ??
            InMemoryVaultStore(
              initialNotes: buildSampleNotes(),
              now: () => sampleTime.add(const Duration(minutes: 5)),
            ),
        scriptRuntime: SandboxedScriptRuntime(
          a2uiCatalogId: RealmA2uiHost.basicCatalogId,
        ),
        now: () => sampleTime.add(const Duration(minutes: 5)),
      );

  group('GrimoireWorkspaceCubit', () {
    test(
      'loads notes, creates note, and bumps revision on block edit',
      () async {
        final cubit = createCubit();
        addTearDown(cubit.close);

        await cubit.load();
        expect(cubit.state, isA<GrimoireWorkspaceReady>());
        final ready = cubit.state as GrimoireWorkspaceReady;
        expect(ready.activeNote?.id, 'vault-overview');
        expect(ready.activeBacklinks, {'script-playground'});

        cubit.updateBlock(
          RichTextBlock(
            id: 'b1-check',
            text: 'Audit AAD cipher bindings',
            style: .checklist,
            checked: true,
          ),
        );
        await cubit.flush();
        final updatedState = cubit.state as GrimoireWorkspaceReady;
        expect(updatedState.activeNote?.revision, 1);
        final checkBlock = updatedState.activeNote!.blocks[1] as RichTextBlock;
        expect(checkBlock.checked, isTrue);

        await cubit.createNote(title: 'Field Notes', excludeFromCloudAi: true);
        final createdState = cubit.state as GrimoireWorkspaceReady;
        expect(createdState.notes.length, 3);
        expect(createdState.activeNote?.title, 'Field Notes');
        expect(createdState.activeNote?.excludeFromCloudAi, isTrue);
      },
    );

    test(
      'finds notes that no cloud AI may read, and executes scripts',
      () async {
        final cubit = createCubit();
        addTearDown(cubit.close);

        await cubit.load();
        cubit.updateSearchQuery('vault');
        var ready = cubit.state as GrimoireWorkspaceReady;
        expect(
          ready.searchHits.map((h) => h.note.id),
          contains('vault-overview'),
        );

        await cubit.runScriptBlock(
          'b4',
          approvedPermissions: const {ScriptPermission.readCurrentNote},
        );
        ready = cubit.state as GrimoireWorkspaceReady;
        expect(ready.scriptResults['b4'], isA<ScriptErrorResult>());

        await cubit.runScriptBlock(
          'b4',
          approvedPermissions: const {
            ScriptPermission.readCurrentNote,
            ScriptPermission.emitA2ui,
          },
        );
        ready = cubit.state as GrimoireWorkspaceReady;
        expect(ready.scriptResults['b4'], isA<ScriptA2uiResult>());
      },
    );

    test('finds only notes with every word, and what was just typed', () async {
      final cubit = createCubit();
      addTearDown(cubit.close);
      await cubit.load(selectNoteId: 'script-playground');
      List<String> found() => [
        for (final hit in (cubit.state as GrimoireWorkspaceReady).searchHits)
          hit.note.id,
      ];

      // The two notes link to each other, but only one has the word.
      cubit.updateSearchQuery('cipher');
      expect(found(), ['vault-overview']);
      cubit.updateSearchQuery('cipher sandboxed');
      expect(found(), isEmpty);

      cubit.updateSearchQuery('šmarnica');
      expect(found(), isEmpty);
      cubit.updateBlock(RichTextBlock(id: 's1', text: 'Šmarnice v gozdu'));
      await cubit.flush();
      expect(found(), isEmpty);
      cubit.updateSearchQuery('smarnic');
      expect(found(), ['script-playground']);
    });

    test('keeps the search while a save is on its way', () async {
      final saveGate = Completer<void>();
      final store = TestStore(buildSampleNotes());
      final cubit = createCubit(store: store);
      addTearDown(cubit.close);
      await cubit.load();
      store.gate = saveGate.future;
      cubit.updateBlock(
        RichTextBlock(
          id: 'b1-check',
          text: 'Audit AAD cipher bindings',
          style: .checklist,
          checked: true,
        ),
      );
      final saving = cubit.flush();
      cubit.updateSearchQuery('sandboxed');
      saveGate.complete();
      await saving;
      final afterSave = cubit.state as GrimoireWorkspaceReady;
      expect(afterSave.searchQuery, 'sandboxed');
      expect(afterSave.searchHits.map((h) => h.note.id), ['script-playground']);
    });
  });

  group('saving', () {
    late TestStore store;
    late GrimoireWorkspaceCubit cubit;
    GrimoireWorkspaceReady ready() => cubit.state as GrimoireWorkspaceReady;
    void type(String text) =>
        cubit.updateBlock(RichTextBlock(id: 's1', text: text));
    String? textOf(NoteDocument? note) =>
        note?.blocks.whereType<RichTextBlock>().firstOrNull?.text;

    setUp(() async {
      store = TestStore(buildSampleNotes());
      cubit = createCubit(store: store);
      addTearDown(() async {
        if (!cubit.isClosed) {
          await cubit.close();
        }
      });
      await cubit.load(selectNoteId: 'script-playground');
    });

    test(
      'a change is on the screen at once, and saved after a '
      'pause',
      () => fakeAsync((time) {
        type('a');
        expect(textOf(ready().activeNote), 'a');
        expect(ready().saving, NoteSaving.saving);
        time.elapse(const Duration(milliseconds: 900));
        type('ab');
        time.elapse(const Duration(milliseconds: 900));
        expect(store.saves, isEmpty);
        time.elapse(const Duration(milliseconds: 200));
        expect(store.saves.map(textOf), ['ab']);
        expect(ready().saving, NoteSaving.saved);
        type('abc');
        time.elapse(const Duration(seconds: 2));
        expect(store.saves.last.revision, 1);
        expect(ready().activeNote!.revision, 2);
      }),
    );

    test('what is typed during a save is saved after it', () async {
      final gate = Completer<void>();
      store.gate = gate.future;
      type('a');
      final saving = cubit.flush();
      type('ab');
      gate.complete();
      await saving;
      expect(store.saves.map(textOf), ['a', 'ab']);
      expect(textOf(ready().activeNote), 'ab');
      expect(ready().saving, NoteSaving.saved);
    });

    test('closing saves what was typed last', () async {
      type('last');
      await cubit.close();
      expect(textOf(await store.getNote('script-playground')), 'last');
    });

    test(
      'without a connection, it waits, says so, and tries '
      'again',
      () => fakeAsync((time) {
        store.failure = const VaultUnavailableException('No connection.');
        type('a');
        time.elapse(const Duration(seconds: 2));
        expect(ready().saving, NoteSaving.unsent);
        type('ab');
        time.elapse(const Duration(seconds: 2));
        expect(ready().saving, NoteSaving.unsent);
        store.hasNoRoom = true;
        type('abc');
        time.elapse(const Duration(seconds: 2));
        expect(ready().saving, NoteSaving.unstored);
        store
          ..failure = null
          ..hasNoRoom = false;
        time.elapse(const Duration(seconds: 12));
        expect(ready().saving, NoteSaving.saved);
        expect(textOf(ready().activeNote), 'abc');
        type('abcd');
        time.elapse(const Duration(seconds: 2));
        expect(ready().statusMessage, isNull);
        expect(textOf(ready().activeNote), 'abcd');
      }),
    );

    test(
      'what is typed while an old change is sent is saved too, also when '
      'the page closes',
      () => fakeAsync((time) {
        store.failure = const VaultUnavailableException('No connection.');
        type('a');
        time.elapse(const Duration(seconds: 2));
        store.failure = null;
        final gate = Completer<void>();
        store.sendGate = gate.future;
        time.elapse(const Duration(seconds: 12));
        type('ab');
        unawaited(cubit.close());
        gate.complete();
        time.flushMicrotasks();
        expect(textOf(store.notes['script-playground']), 'ab');
      }),
    );

    test('says when the server does not take a note, until it is '
        'changed', () async {
      store.failure = const VaultUnavailableException('No.', canRetry: false);
      type('too long');
      await cubit.flush();
      expect(ready().saving, NoteSaving.refused);
      store.failure = null;
      type('short');
      await cubit.flush();
      expect(ready().saving, NoteSaving.saved);
    });

    test('goes on in the copy if another device was faster, with what was '
        'typed since', () async {
      store.changeElsewhere('script-playground', 'theirs');
      final gate = Completer<void>();
      store.gate = gate.future;
      type('mine');
      final saving = cubit.flush();
      type('mine, more');
      gate.complete();
      await saving;
      expect(ready().activeNote!.title, 'Interactive Script Guide (copy)');
      expect(textOf(ready().activeNote), 'mine, more');
      expect(ready().statusMessage, contains('another device too'));
      expect(textOf(await store.getNote('script-playground')), 'theirs');
      expect(textOf(await store.getNote(ready().activeNote!.id)), 'mine, more');
      expect(ready().notes, hasLength(3));
      type('and more');
      cubit.setTitle('Mine');
      await cubit.flush();
      expect(ready().notes, hasLength(3));
    });

    test('a title that was typed during a conflict goes to the copy', () async {
      store.changeElsewhere('script-playground', 'theirs');
      final gate = Completer<void>();
      store.gate = gate.future;
      type('mine');
      final saving = cubit.flush();
      cubit
        ..setTitle('Interactive')
        ..setCloudAi({'script-playground'}, isAllowed: false);
      gate.complete();
      await saving;
      expect(ready().activeNote!.title, 'Interactive');
      expect(ready().activeNote!.excludeFromCloudAi, isTrue);
      expect(ready().notes, hasLength(3));
    });

    test('a conflict after closing keeps what was typed last', () async {
      store.changeElsewhere('script-playground', 'theirs');
      final gate = Completer<void>();
      store.gate = gate.future;
      type('mine');
      unawaited(cubit.flush());
      type('mine, more');
      final closing = cubit.close();
      gate.complete();
      await closing;
      expect(store.notes.values.map(textOf), contains('mine, more'));
      expect(textOf(store.notes['script-playground']), 'theirs');
    });

    test('a note that is being deleted is not saved again', () async {
      await cubit.createNote(title: 'New');
      final id = ready().activeNote!.id;
      cubit.updateBlock(RichTextBlock(id: 'b1', text: 'typed'));
      final gate = Completer<void>();
      store.deleteGate = gate.future;
      final deleting = cubit.deleteNote(id);
      cubit.updateBlock(RichTextBlock(id: 'b1', text: 'too late'));
      await cubit.flush();
      gate.complete();
      await deleting;
      await cubit.flush();
      expect(store.notes, isNot(contains(id)));
      expect(store.notes, hasLength(2));
      expect(ready().saving, NoteSaving.saved);
    });

    test('what is typed during a delete that fails is saved, also when '
        'closing', () async {
      final gate = Completer<void>();
      store
        ..deleteGate = gate.future
        ..deleteFailure = const VaultUnavailableException('No connection.');
      final deleting = cubit.deleteNote('script-playground');
      type('still here');
      await cubit.flush();
      expect(store.saves, isEmpty);
      final closing = cubit.close();
      gate.complete();
      await closing;
      await deleting;
      expect(textOf(store.notes['script-playground']), 'still here');
    });

    test('a delete while a conflict is looked into deletes nothing', () async {
      store.changeElsewhere('script-playground', 'theirs');
      final gate = Completer<void>();
      store.getGate = gate.future;
      type('mine');
      final saving = cubit.flush();
      await pumpEventQueue();
      final deleting = cubit.deleteNote('script-playground');
      gate.complete();
      await saving;
      await deleting;
      expect(textOf(store.notes['script-playground']), 'theirs');
    });

    test('a conflict of another note does not stop a delete', () async {
      store.changeElsewhere('script-playground', 'theirs');
      type('mine');
      unawaited(cubit.flush());
      await cubit.deleteNote('vault-overview');
      expect(store.notes, isNot(contains('vault-overview')));
    });

    test('text that was not saved is kept if a delete finds a newer '
        'version', () async {
      store.changeElsewhere('script-playground', 'theirs');
      type('mine');
      await cubit.deleteNote('script-playground');
      expect(textOf(ready().activeNote), 'mine');
      expect(store.notes.values.map(textOf), containsAll(['mine', 'theirs']));
      expect(ready().saving, NoteSaving.saved);
    });

    test('keeps the text of a note that was deleted elsewhere', () async {
      store.notes.remove('script-playground');
      type('mine');
      await cubit.flush();
      expect(ready().statusMessage, contains('was deleted on another device'));
      expect(textOf(ready().activeNote), 'mine');
      expect(ready().notes, hasLength(2));
    });

    test(
      'follows a conflict that is found only when sending '
      'later',
      () => fakeAsync((time) {
        store.failure = const VaultUnavailableException('No connection.');
        type('mine');
        time.elapse(const Duration(seconds: 2));
        store
          ..failure = null
          ..changeElsewhere('script-playground', 'theirs');
        time.elapse(const Duration(seconds: 12));
        expect(ready().statusMessage, contains('another device too'));
        expect(textOf(ready().activeNote), 'mine');
        expect(ready().saving, NoteSaving.saved);
      }),
    );

    test('refresh shows what others changed, but not over a change '
        'here', () async {
      store.changeElsewhere('vault-overview', 'theirs');
      await cubit.refresh();
      cubit.selectNote('vault-overview');
      expect(textOf(ready().activeNote), 'theirs');

      cubit.selectNote('script-playground');
      final gate = Completer<void>();
      store.gate = gate.future;
      final refreshing = cubit.refresh();
      store.changeElsewhere('script-playground', 'theirs');
      type('mine');
      gate.complete();
      await refreshing;
      expect(textOf(ready().activeNote), 'mine');
      await cubit.flush();
      expect(textOf(ready().activeNote), 'mine');
      expect(textOf(await store.getNote('script-playground')), 'theirs');
    });

    test(
      'notes that this device had kept give way to the newest ones as soon as '
      'the server can be reached',
      () => fakeAsync((time) {
        final note = NoteDocument(
          id: 'n1',
          title: 'Plan',
          blocks: [RichTextBlock(id: 's1', text: 'old')],
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        );
        const failure = VaultUnavailableException('No connection.');
        final store = TestStore([note])
          ..isOffline = true
          ..refreshFailure = failure;
        final cubit = GrimoireWorkspaceCubit(
          vaultStore: store,
          scriptRuntime: const SandboxedScriptRuntime(a2uiCatalogId: 'x'),
        );
        unawaited(cubit.load());
        time.flushMicrotasks();
        GrimoireWorkspaceReady ready() => cubit.state as GrimoireWorkspaceReady;
        expect(ready().isOffline, isTrue);
        store.changeElsewhere('n1', 'new');
        time.elapse(GrimoireWorkspaceCubit.retryDelay * 2);
        expect(ready().isOffline, isTrue);

        // A server that hangs is asked only once, and holds no text back.
        final hanging = Completer<void>();
        store
          ..refreshGate = hanging.future
          ..refreshes = 0;
        time.elapse(const Duration(minutes: 5));
        expect(store.refreshes, 1);
        hanging.complete();
        time.flushMicrotasks();

        store.refreshFailure = null;
        time.elapse(GrimoireWorkspaceCubit.retryDelay);
        expect(ready().isOffline, isFalse);
        final block = ready().activeNote!.blocks.single as RichTextBlock;
        expect(block.text, 'new');
        unawaited(cubit.close());
        time.flushMicrotasks();
        expect(time.pendingTimers, isEmpty);
      }),
    );

    test('deletes a note, but not one that changed elsewhere', () async {
      await cubit.deleteNote('script-playground');
      expect(ready().notes.map((n) => n.id), ['vault-overview']);
      expect(ready().activeNote?.id, 'vault-overview');

      store.changeElsewhere('vault-overview', 'theirs');
      await cubit.deleteNote('vault-overview');
      expect(ready().statusMessage, contains('Look at it again'));
      expect(textOf(ready().activeNote), 'theirs');

      store.failure = const VaultUnavailableException('No connection.');
      await cubit.deleteNote('vault-overview');
      expect(ready().statusMessage, contains('still here'));
      expect(ready().notes, hasLength(1));
      store.failure = null;
      await cubit.deleteNote('vault-overview');
      expect(ready().notes, isEmpty);
    });

    test('a new note has an id that says nothing about it', () async {
      await cubit.createNote(title: 'Doctor at 7');
      expect(isBlobId(ready().activeNote!.id), isTrue);
      expect(await store.getNote(ready().activeNote!.id), isNotNull);
      cubit.setTitle('   ');
      expect(ready().activeNote!.title, 'Untitled');
    });

    test(
      'opens several notes to cloud AI at once, and saves only those',
      () async {
        Future<Set<String>> closed() async => {
          for (final note in await store.listNotes())
            if (note.excludeFromCloudAi) note.id,
        };
        final before = [for (final note in ready().notes) note.id];
        cubit.setCloudAi({'vault-overview', 'gone'}, isAllowed: true);
        await cubit.flush();
        expect(await closed(), isEmpty);
        cubit.setCloudAi(before.toSet(), isAllowed: false);
        expect(ready().saving, NoteSaving.saving);
        await cubit.flush();
        expect(await closed(), before.toSet());
        expect([for (final note in ready().notes) note.id], before);

        final revisions = [for (final note in ready().notes) note.revision];
        cubit.setCloudAi(before.toSet(), isAllowed: false);
        await cubit.flush();
        expect([for (final note in ready().notes) note.revision], revisions);
      },
    );

    group('closing a note to cloud AI that another device has changed', () {
      const id = 'script-playground';
      NoteDocument shown() =>
          ready().notes.singleWhere((note) => note.id == id);

      setUp(() => store.changeElsewhere(id, 'theirs'));

      test('closes their version, without a copy', () async {
        cubit.setCloudAi({id}, isAllowed: false);
        await cubit.flush();
        expect(ready().notes, hasLength(2));
        expect(textOf(shown()), 'theirs');
        expect(shown().excludeFromCloudAi, isTrue);
        expect(store.notes, hasLength(2));
        expect(textOf(store.notes[id]), 'theirs');
        expect(store.notes[id]!.excludeFromCloudAi, isTrue);
        expect(ready().statusMessage, contains('now shows that text'));
      });

      test('also when the notes are locked meanwhile', () async {
        final gate = Completer<void>();
        store.gate = gate.future;
        cubit.setCloudAi({id}, isAllowed: false);
        final closing = cubit.close();
        gate.complete();
        await closing;
        expect(textOf(store.notes[id]), 'theirs');
        expect(store.notes[id]!.excludeFromCloudAi, isTrue);
      });

      test('keeps what was typed at the same time', () async {
        type('mine');
        cubit.setCloudAi({id}, isAllowed: false);
        await cubit.flush();
        expect(ready().notes, hasLength(3));
        expect(textOf(ready().activeNote), 'mine');
        expect(textOf(store.notes[id]), 'theirs');
        expect(store.notes[id]!.excludeFromCloudAi, isTrue);
      });

      test('keeps what was typed during the save', () async {
        final gate = Completer<void>();
        store.gate = gate.future;
        cubit.setCloudAi({id}, isAllowed: false);
        final saving = cubit.flush();
        type('mine');
        gate.complete();
        await saving;
        expect(textOf(ready().activeNote), 'mine');
        expect(ready().activeNote!.id, isNot(id));
        expect(ready().activeNote!.excludeFromCloudAi, isTrue);
        expect(textOf(shown()), 'theirs');
        expect(shown().excludeFromCloudAi, isTrue);
      });

      test('keeps text that no server has yet', () async {
        store.failure = const VaultUnavailableException('No connection.');
        type('mine');
        await cubit.flush();
        cubit.setCloudAi({id}, isAllowed: false);
        store.failure = null;
        await cubit.flush();
        expect(store.notes.values.map(textOf), containsAll(['mine', 'theirs']));
      });

      test('opens theirs only if the person has opened it here', () async {
        final note = store.notes[id]!;
        store.notes[id] = note.copyWith(excludeFromCloudAi: true);
        type('mine');
        type('Sandboxed JS runs locally with explicit capability grants.');
        await cubit.flush();
        expect(store.notes[id]!.excludeFromCloudAi, isTrue);
        expect(shown().excludeFromCloudAi, isTrue);

        store.changeElsewhere(id, 'theirs again');
        cubit.setCloudAi({id}, isAllowed: true);
        await cubit.flush();
        expect(textOf(store.notes[id]), 'theirs again');
        expect(store.notes[id]!.excludeFromCloudAi, isFalse);
      });

      test('says that theirs is in the trash', () async {
        store.notes[id] = store.notes[id]!.movedToTrash(DateTime.utc(2027));
        cubit.setCloudAi({id}, isAllowed: false);
        await cubit.flush();
        expect(ready().statusMessage, contains('in the trash'));
        expect(ready().trash.single.excludeFromCloudAi, isTrue);
      });

      test('shows their text if closing it had to wait', () {
        fakeAsync((time) {
          store.unsent[id] = store.notes[id]!.copyWith(
            excludeFromCloudAi: true,
          );
          store.onlyCloses.add(id);
          final later = createCubit(store: store);
          GrimoireWorkspaceReady now() => later.state as GrimoireWorkspaceReady;
          unawaited(later.load(selectNoteId: id));
          time.flushMicrotasks();
          store.changeElsewhere(id, 'theirs again');
          time.elapse(GrimoireWorkspaceCubit.retryDelay);
          expect(textOf(now().activeNote), 'theirs again');
          expect(now().activeNote!.excludeFromCloudAi, isTrue);
          expect(now().notes, hasLength(2));
          expect(now().statusMessage, contains('now shows that text'));
          unawaited(later.close());
          time.flushMicrotasks();
        });
      });

      test('leaves a copy that cannot be deleted', () async {
        store.deleteFailure = const VaultUnavailableException('No.');
        cubit.setCloudAi({id}, isAllowed: false);
        await cubit.flush();
        expect(ready().notes, hasLength(3));
        expect(store.notes[id]!.excludeFromCloudAi, isTrue);
      });
    });

    test('counts notes that cannot be read', () async {
      store.unreadableCount = 2;
      await cubit.refresh();
      expect(ready().unreadableCount, 2);
    });
  });

  group('GrimoireWorkspaceScreen widget & a11y', () {
    Widget buildHarness({
      required GrimoireWorkspaceCubit cubit,
      required AppBootstrap bootstrap,
      required Brightness brightness,
      VoidCallback? onLock,
      void Function(ValueChanged<String> showNote)? onAsk,
    }) => BlocProvider<GrimoireWorkspaceCubit>.value(
      value: cubit,
      child: RealmApp(
        title: 'Example Realm',
        branding: bootstrap.branding,
        brightness: brightness,
        home: GrimoireWorkspaceScreen(
          bootstrap: bootstrap,
          onLock: onLock,
          onAsk: onAsk,
        ),
      ),
    );

    testWidgets('renders light and dark themes with two AppBranding seeds', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final first = AppBootstrap(
        branding: AppBranding(
          name: 'Example Grimoire',
          primaryColorArgb: 0xFF283593,
        ),
        capabilities: AppCapabilities(
          aiAssistantEnabled: true,
          enabledModules: const {'grimoire'},
        ),
      );
      final second = AppBootstrap(
        branding: AppBranding(
          name: 'Second Grimoire',
          primaryColorArgb: 0xFF1B5E20,
        ),
      );

      final cubit1 = createCubit();
      addTearDown(cubit1.close);
      await cubit1.load();

      await tester.pumpWidget(
        buildHarness(cubit: cubit1, bootstrap: first, brightness: .light),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('grimoire_scaffold')), findsOneWidget);
      expect(find.text('Example Grimoire'), findsOneWidget);
      expect(find.text('Local RAG A2UI Surface Ready'), findsOneWidget);
      final lightScheme = RealmStyle.of(
        tester.element(find.byKey(const ValueKey('grimoire_scaffold'))),
      );
      expect(lightScheme.brightness, Brightness.light);

      final cubit2 = createCubit();
      addTearDown(cubit2.close);
      await cubit2.load();

      await tester.pumpWidget(
        buildHarness(cubit: cubit2, bootstrap: second, brightness: .dark),
      );
      await tester.pumpAndSettle();

      expect(find.text('Second Grimoire'), findsOneWidget);
      expect(find.byKey(const ValueKey('realm_a2ui_disabled_card')), findsOne);
      final darkScheme = RealmStyle.of(
        tester.element(find.byKey(const ValueKey('grimoire_scaffold'))),
      );
      expect(darkScheme.brightness, Brightness.dark);
      expect(darkScheme.colors.brand, isNot(equals(lightScheme.colors.brand)));
    });

    testWidgets('supports interactive blocks, asking, locking, and a11y', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final cubit = createCubit();
      addTearDown(cubit.close);
      await cubit.load();
      NoteSaving? savedWhenLocked;

      final bootstrap = AppBootstrap(
        branding: AppBranding(
          name: 'Example Grimoire',
          primaryColorArgb: 0xFF283593,
        ),
        capabilities: AppCapabilities(
          aiAssistantEnabled: true,
          enabledModules: const {'grimoire'},
        ),
      );

      try {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          buildHarness(
            cubit: cubit,
            bootstrap: bootstrap,
            brightness: .light,
            onLock: () => savedWhenLocked =
                (cubit.state as GrimoireWorkspaceReady).saving,
            onAsk: (showNote) => showNote('script-playground'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('grimoire_note_vault-overview')),
        );
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpAndSettle();

        // Toggle checklist block
        await tester.tap(
          find.byKey(const ValueKey('grimoire_checklist_b1-check')),
        );
        await tester.pumpAndSettle();
        expect(
          ((cubit.state as GrimoireWorkspaceReady).activeNote!.blocks[1]
                  as RichTextBlock)
              .checked,
          isTrue,
        );

        // Toggle web embed interactive mode
        await tester.tap(
          find.byKey(const ValueKey('grimoire_embed_toggle_b3')),
        );
        await tester.pumpAndSettle();
        expect(
          ((cubit.state as GrimoireWorkspaceReady).activeNote!.blocks[3]
                  as WebEmbedBlock)
              .allowInteractive,
          isTrue,
        );

        // Execute script block emitting A2UI
        await tester.tap(find.byKey(const ValueKey('grimoire_script_run_b4')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('realm_a2ui_surface_script_b4')),
          findsOneWidget,
        );

        // Navigate via NoteLinkBlock and back via backlink ActionChip
        await tester.tap(find.byKey(const ValueKey('grimoire_link_b2')));
        await tester.pumpAndSettle();
        expect(
          (cubit.state as GrimoireWorkspaceReady).activeNote?.id,
          'script-playground',
        );

        await tester.tap(
          find.byKey(const ValueKey('grimoire_backlink_vault-overview')),
        );
        await tester.pumpAndSettle();
        expect(
          (cubit.state as GrimoireWorkspaceReady).activeNote?.id,
          'vault-overview',
        );

        // Say what cloud AI may read, and ask.
        await tester.tap(find.byKey(const ValueKey('grimoire_cloud_ai_chip')));
        await tester.pumpAndSettle();
        expect(
          (cubit.state as GrimoireWorkspaceReady)
              .activeNote!
              .excludeFromCloudAi,
          isFalse,
        );
        await tester.tap(find.byKey(const ValueKey('grimoire_ask_button')));
        await tester.pumpAndSettle();
        expect(
          (cubit.state as GrimoireWorkspaceReady).activeNote?.id,
          'script-playground',
        );

        // Locking first saves what was typed.
        await tester.tap(
          find.byKey(const ValueKey('grimoire_note_script-playground')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('grimoire_text_s1')),
          'Typed just now',
        );
        await tester.tap(find.byKey(const ValueKey('grimoire_lock_button')));
        await tester.pumpAndSettle();
        expect(savedWhenLocked, NoteSaving.saved);

        expect(
          find.byKey(const ValueKey('grimoire_active_note_title')),
          findsOneWidget,
        );

        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        await tester.binding.setSurfaceSize(null);
        semantics.dispose();
      }
    });

    for (final (name, size, scale, brightness, color) in const [
      ('a phone', Size(390, 844), 1.0, Brightness.light, 0xFF283593),
      ('a desktop', Size(1280, 800), 1.0, Brightness.dark, 0xFF2E7D32),
      ('a small phone', Size(320, 640), 1.0, Brightness.dark, 0xFF283593),
      ('large text', Size(844, 390), 2.0, Brightness.light, 0xFF2E7D32),
    ]) {
      testWidgets('finds a note by a word in it, on $name', (tester) async {
        final semantics = tester.ensureSemantics();
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(size);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final cubit = createCubit(
          store: InMemoryVaultStore(
            initialNotes: [
              ...buildSampleNotes(),
              NoteDocument(
                id: 'jam',
                title: 'Marmelada',
                createdAt: sampleTime,
                updatedAt: sampleTime,
                blocks: [
                  RichTextBlock(
                    id: 'b1',
                    text: 'Za zimo\nNajprej operi kozarce in kuhaj češnje eno uro',
                  ),
                ],
              ),
            ],
          ),
        );
        addTearDown(cubit.close);
        await cubit.load();
        await tester.pumpWidget(
          buildHarness(
            cubit: cubit,
            bootstrap: AppBootstrap(
              branding: AppBranding(
                name: 'Example Grimoire',
                primaryColorArgb: color,
              ),
            ),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        Finder byKey(String key) => find.byKey(ValueKey(key));

        expect(byKey('grimoire_search_clear'), findsNothing);
        await tester.enterText(byKey('grimoire_search_field'), 'cesnje kuhaj');
        await tester.pumpAndSettle();
        expect(find.text('1 note found'), findsOneWidget);
        expect(byKey('grimoire_note_vault-overview'), findsNothing);
        expect(
          find.textContaining('kuhaj češnje eno uro', findRichText: true),
          findsOneWidget,
        );
        for (final guideline in [
          textContrastGuideline,
          androidTapTargetGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline));
        }

        // The words are still there after a look at the note.
        await tester.ensureVisible(byKey('grimoire_note_jam'));
        await tester.pumpAndSettle();
        await tester.tap(byKey('grimoire_note_jam'));
        await tester.pumpAndSettle();
        expect((cubit.state as GrimoireWorkspaceReady).activeNote?.id, 'jam');
        if (size.width < 900) {
          await tester.ensureVisible(byKey('grimoire_all_notes_button'));
          await tester.pumpAndSettle();
          await tester.tap(byKey('grimoire_all_notes_button'));
          await tester.pumpAndSettle();
        }
        expect(find.text('1 note found'), findsOneWidget);

        await tester.enterText(byKey('grimoire_search_field'), 'zebra');
        await tester.pumpAndSettle();
        expect(find.text('No notes match.'), findsOneWidget);
        await tester.ensureVisible(byKey('grimoire_search_clear'));
        await tester.pumpAndSettle();
        await tester.tap(byKey('grimoire_search_clear'));
        await tester.pumpAndSettle();
        expect(byKey('grimoire_note_vault-overview'), findsOneWidget);
        expect(byKey('grimoire_search_count'), findsNothing);
        expect(byKey('grimoire_search_clear'), findsNothing);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }

    testWidgets(
      'shows what another device wrote, and goes on in a copy after a '
      'conflict',
      (tester) async {
        final store = TestStore(buildSampleNotes());
        final cubit = createCubit(store: store);
        addTearDown(cubit.close);
        await cubit.load(selectNoteId: 'script-playground');
        await tester.pumpWidget(
          buildHarness(
            cubit: cubit,
            bootstrap: AppBootstrap(
              branding: AppBranding(
                name: 'Example Grimoire',
                primaryColorArgb: 0xFF283593,
              ),
            ),
            brightness: .light,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('grimoire_note_script-playground')),
        );
        await tester.pumpAndSettle();
        final field = find.byKey(const ValueKey('grimoire_text_s1'));
        store.changeElsewhere('script-playground', 'theirs');
        await cubit.refresh();
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: field, matching: find.text('theirs')),
          findsOneWidget,
        );
        store.changeElsewhere('script-playground', 'theirs again');
        await tester.enterText(field, 'mine');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: field, matching: find.text('mine')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('grimoire_status_message')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('writes, changes and deletes a note', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final cubit = createCubit();
      addTearDown(cubit.close);
      await cubit.load();
      GrimoireWorkspaceReady ready() => cubit.state as GrimoireWorkspaceReady;
      Finder byKey(String key) => find.byKey(ValueKey(key));
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        buildHarness(
          cubit: cubit,
          bootstrap: AppBootstrap(
            branding: AppBranding(
              name: 'Example Grimoire',
              primaryColorArgb: 0xFF283593,
            ),
          ),
          brightness: .dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(byKey('grimoire_lock_button'), findsNothing);
      await tap(byKey('grimoire_new_note_button'));
      await tester.enterText(byKey('grimoire_new_note_title'), 'Shopping');
      await tap(byKey('grimoire_new_note_submit'));
      await tester.enterText(byKey('grimoire_text_b1'), 'For the weekend ');
      await tester.pump();
      // The field keeps the space that was just typed.
      expect(find.text('For the weekend '), findsOneWidget);
      final title = byKey('grimoire_active_note_title').first;
      await tester.enterText(title, '');
      await tester.pump();
      expect(ready().activeNote!.title, 'Untitled');
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: title, matching: find.byType(EditableText)),
            )
            .controller
            .text,
        isEmpty,
      );
      await tester.enterText(title, 'Groceries ');
      await tap(byKey('grimoire_add_checklist_block'));
      // The new part has the focus already.
      tester.testTextInput.enterText('Milk');
      await tester.pumpAndSettle();
      await tap(byKey('grimoire_checklist_todo-2'));
      await tap(byKey('grimoire_text_menu_b1'));
      await tap(byKey('grimoire_text_style_heading2'));
      expect(ready().activeNote!.title, 'Groceries');
      expect(ready().activeNote!.blocks, [
        RichTextBlock(id: 'b1', text: 'For the weekend ', style: .heading2),
        RichTextBlock(
          id: 'todo-2',
          text: 'Milk',
          style: .checklist,
          checked: true,
        ),
      ]);
      await tap(byKey('grimoire_text_menu_b1'));
      await tap(byKey('grimoire_text_delete'));
      expect(ready().activeNote!.blocks, hasLength(1));
      expect(find.text('Saving…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tap(byKey('grimoire_delete_note_button'));
      expect(ready().notes, hasLength(2));
      expect(ready().trash.single.title, 'Groceries');
      expect(find.text('Groceries'), findsNothing);

      // A small screen shows the list or a note.
      expect(byKey('grimoire_active_note_title'), findsNothing);
      await tap(byKey('grimoire_note_vault-overview'));
      expect(byKey('grimoire_search_field'), findsNothing);
      await tap(byKey('grimoire_all_notes_button'));
      expect(byKey('grimoire_search_field'), findsOneWidget);
    });
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_notes/grimoire_notes.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import 'test_store.dart';

const _lost = VaultUnavailableException('The server cannot be reached.');

void main() {
  final time = DateTime(2026, 12, 26, 14, 5);
  NoteDocument note(String title) => NoteDocument(
    id: newBlobId(),
    title: title,
    createdAt: time,
    updatedAt: time,
    blocks: [RichTextBlock(id: 'b1', text: 'Text of $title')],
  );
  ImportFile file(String path, String text) =>
      ImportFile(path: path, bytes: utf8.encode(text));
  Future<GrimoireWorkspaceCubit> open(TestStore store) async {
    final cubit = GrimoireWorkspaceCubit(
      vaultStore: store,
      scriptRuntime: const SandboxedScriptRuntime(a2uiCatalogId: 'x'),
      now: () => time,
    );
    await cubit.load();
    return cubit;
  }

  GrimoireWorkspaceReady ready(GrimoireWorkspaceCubit cubit) =>
      cubit.state as GrimoireWorkspaceReady;

  group('addNotes', () {
    test('saves all, and shows them as saved', () async {
      final store = TestStore([note('Old')]);
      final cubit = await open(store);
      addTearDown(cubit.close);
      final notes = [for (var i = 0; i < 5; i++) note('$i')];
      final counts = <int>[];
      expect(await cubit.addNotes(notes, onSaved: counts.add), 0);
      expect(counts, [1, 2, 3, 4, 5]);
      expect(
        [for (final note in ready(cubit).notes) note.title],
        ['0', '1', '2', '3', '4', 'Old'],
      );
      // So that the list has the same order the next time.
      expect(store.saves.map((note) => note.title), ['4', '3', '2', '1', '0']);
      expect(ready(cubit).saving, NoteSaving.saved);
      for (final note in ready(cubit).notes) {
        expect(note, store.notes[note.id]);
      }
      // The next change builds on what was saved.
      cubit
        ..selectNote(notes[2].id)
        ..setTitle('Changed');
      await cubit.flush();
      expect(store.notes[notes[2].id]!.title, 'Changed');
      expect(store.notes[notes[2].id]!.revision, 1);
    });

    test('what is typed meanwhile goes first, and is not lost', () async {
      final old = note('Old');
      final store = TestStore([old]);
      final cubit = await open(store);
      addTearDown(cubit.close);
      final gate = Completer<void>();
      store.gate = gate.future;
      final notes = [for (var i = 0; i < 4; i++) note('$i')];
      final adding = cubit.addNotes(notes);
      cubit
        ..selectNote(old.id)
        ..setTitle('Typed')
        ..selectNote(notes[0].id)
        ..setTitle('Typed too');
      gate.complete();
      await adding;
      expect(store.saves.map((note) => note.title), [
        '3',
        'Typed too',
        'Typed',
        '2',
        '1',
      ]);
      expect(ready(cubit).saving, NoteSaving.saved);
    });

    test('waits when the connection is lost, and goes on later', () async {
      final old = note('Old');
      final store = TestStore([old]);
      final cubit = await open(store);
      final notes = [for (var i = 0; i < 5; i++) note('$i')];
      final waiting = await cubit.addNotes(
        notes,
        onSaved: (count) => store.failure = count == 2 ? _lost : store.failure,
      );
      // One was tried in vain, and the last two were not even tried.
      expect(waiting, 3);
      expect(store.saves, hasLength(3));
      expect(ready(cubit).notes, hasLength(6));
      expect(ready(cubit).saving, NoteSaving.unstored);
      expect(await cubit.finish(), isFalse); // Leaving would lose one.

      store.failure = null;
      cubit
        ..selectNote(old.id)
        ..setTitle('Typed');
      await cubit.flush();
      await store.sendUnsent();
      expect(store.notes, hasLength(6));
      expect(await cubit.finish(), isTrue);
      await cubit.close();
    });

    test('a change of a note that is saved already stays', () async {
      final store = TestStore(const []);
      final cubit = await open(store);
      addTearDown(cubit.close);
      final notes = [for (var i = 0; i < 3; i++) note('$i')];
      await cubit.addNotes(
        notes,
        onSaved: (count) {
          if (count == 1) {
            cubit
              ..selectNote(notes[2].id)
              ..setTitle('Changed');
          }
        },
      );
      final shown = ready(cubit).notes.last;
      expect((shown.title, shown.revision), ('Changed', 1));
      expect(shown, store.notes[notes[2].id]);
    });

    test('a note that is deleted before its turn does not come back', () async {
      final store = TestStore([note('Old')]);
      final cubit = await open(store);
      addTearDown(cubit.close);
      final gate = Completer<void>();
      store.gate = gate.future;
      final notes = [note('0'), note('1')];
      final adding = cubit.addNotes(notes);
      final moving = cubit.moveToTrash(notes[0].id);
      gate.complete();
      await adding;
      await moving;
      expect(store.notes[notes[0].id]!.isInTrash, isTrue);
      expect(ready(cubit).trash.single.id, notes[0].id);
    });
  });

  for (final (name, size, scale, brightness, color) in const [
    ('a phone', Size(390, 844), 1.0, Brightness.light, 0xFF283593),
    ('a desktop', Size(1280, 800), 1.0, Brightness.dark, 0xFF2E7D32),
    ('a small phone', Size(320, 640), 1.0, Brightness.dark, 0xFF283593),
    ('large text', Size(844, 390), 2.0, Brightness.light, 0xFF2E7D32),
  ]) {
    testWidgets('imports files, on $name', (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(size);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final store = TestStore(const []);
      final cubit = await open(store);
      addTearDown(cubit.close);
      var files = <ImportFile>[];
      final asked = <bool>[];
      await tester.pumpWidget(
        _App(
          cubit: cubit,
          brightness: brightness,
          color: color,
          pick: ({required isFolder}) async {
            asked.add(isFolder);
            return files;
          },
        ),
      );
      await tester.pumpAndSettle();
      Future<void> check() async {
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
        for (final guideline in [
          textContrastGuideline,
          androidTapTargetGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline));
        }
      }

      await _tap(tester, 'button');
      await check();
      await _tap(tester, 'folder'); // Chooses nothing.
      expect(find.textContaining('Choose Markdown files'), findsOneWidget);

      files = [
        file('A.md', 'See [[B]]'),
        file('B.md', 'b'),
        const ImportFile(path: 'c.png', bytes: null),
        for (var i = 0; i < 22; i++)
          ImportFile(path: 'broken $i.md', bytes: null),
      ];
      await _tap(tester, 'cloud_ai');
      await _tap(tester, 'files');
      expect(asked, [true, false]);
      expect(find.text('2 new notes found.'), findsOneWidget);
      expect(find.textContaining('One other file is left out'), findsOneWidget);
      expect(find.text('"broken 19.md" could not be read.'), findsOneWidget);
      expect(find.text('And 2 more like these.'), findsOneWidget);
      expect(store.notes, isEmpty);
      await check();

      final gate = Completer<void>();
      store.gate = gate.future;
      await _tap(tester, 'add', settles: false);
      expect(find.text('0 of 2 notes are saved.'), findsOneWidget);
      expect(find.byKey(const ValueKey('grimoire_import_close')), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('2 notes are in your vault now.'), findsOneWidget);
      expect(store.notes.values.map((note) => note.excludeFromCloudAi), [
        ...[false, false],
      ]);
      await check();
      await _tap(tester, 'close');
      expect(find.text('A'), findsWidgets);

      await _tap(tester, 'button');
      await _tap(tester, 'files');
      expect(find.text('There is no new note in there.'), findsOneWidget);
      expect(find.textContaining('2 notes are here already'), findsOneWidget);
      expect(find.byKey(const ValueKey('grimoire_import_add')), findsNothing);
      await _tap(tester, 'close');
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('says what still has to be sent', (tester) async {
    final store = TestStore([note('Old')])..failure = _lost;
    final cubit = await open(store);
    await tester.pumpWidget(
      _App(
        cubit: cubit,
        pick: ({required isFolder}) async => [
          file('A.md', ''),
          file('B.md', ''),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'button');
    await _tap(tester, 'files');
    await _tap(tester, 'add');
    expect(find.textContaining('2 of them are not on the'), findsOneWidget);
    store.failure = null;
    await _tap(tester, 'close');
    await cubit.flush();
    await tester.pump(const Duration(seconds: 11)); // The next try.
    await tester.pumpAndSettle();
    expect(store.notes, hasLength(3));
    await tester.runAsync(cubit.close);
  });

  testWidgets('needs a connection', (tester) async {
    final cubit = await open(TestStore([note('Old')])..isOffline = true);
    await tester.pumpWidget(
      _App(cubit: cubit, pick: ({required isFolder}) async => fail('asked')),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'button');
    expect(find.textContaining('once it is back'), findsOneWidget);
    expect(find.byKey(const ValueKey('grimoire_import_files')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(cubit.close);
  });

  testWidgets('files that come late, or after the vault is locked', (
    tester,
  ) async {
    final cubit = await open(TestStore(const []));
    final choices = <Completer<List<ImportFile>>>[];
    await tester.pumpWidget(
      _App(
        cubit: cubit,
        pick: ({required isFolder}) {
          choices.add(Completer());
          return choices.last.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'button');
    await _tap(tester, 'files'); // The browser never says that they gave up.
    await _tap(tester, 'files');
    choices[1].complete([file('Second.md', '')]);
    await tester.pumpAndSettle();
    choices[0].complete([file('A.md', ''), file('B.md', '')]);
    await tester.pumpAndSettle();
    expect(find.text('One new note found.'), findsOneWidget);
    await tester.runAsync(cubit.close);
    await tester.pumpAndSettle();
    expect(find.text('One new note found.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a vault that would be too full', (tester) async {
    final store = TestStore(const [])..unreadableCount = maxNotes - 1;
    final cubit = await open(store);
    addTearDown(cubit.close);
    await tester.pumpWidget(
      _App(
        cubit: cubit,
        pick: ({required isFolder}) async => [
          file('A.md', ''),
          file('B.md', ''),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'button');
    await _tap(tester, 'files');
    expect(find.textContaining('has room for 1 more'), findsOneWidget);
    expect(find.byKey(const ValueKey('grimoire_import_add')), findsNothing);
  });
}

Future<void> _tap(
  WidgetTester tester,
  String name, {
  bool settles = true,
}) async {
  final finder = find.byKey(ValueKey('grimoire_import_$name'));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  if (settles) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

class _App extends StatelessWidget {
  const _App({
    required this.cubit,
    required this.pick,
    this.brightness = Brightness.light,
    this.color = 0xFF283593,
  });

  final GrimoireWorkspaceCubit cubit;
  final PickImport pick;
  final Brightness brightness;
  final int color;

  @override
  Widget build(BuildContext context) {
    final branding = AppBranding(
      name: 'Example Grimoire',
      primaryColorArgb: color,
    );
    return BlocProvider.value(
      value: cubit,
      child: RealmApp(
        title: 'Example Realm',
        branding: branding,
        brightness: brightness,
        home: GrimoireWorkspaceScreen(
          bootstrap: AppBootstrap(
            branding: branding,
            capabilities: AppCapabilities(aiAssistantEnabled: true),
          ),
          pickImport: pick,
          canPickFolder: true,
        ),
      ),
    );
  }
}

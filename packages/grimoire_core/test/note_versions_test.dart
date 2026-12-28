import 'package:grimoire_core/grimoire_core.dart';
import 'package:test/test.dart';

void main() {
  test('a store in memory keeps a version every ten minutes, and those that '
      'it is told to', () async {
    var now = DateTime.utc(2026, 12, 28, 9);
    final store = InMemoryVaultStore(now: () => now);
    var note = await store.saveNote(
      NoteDocument(id: 'n', title: '0', createdAt: now, updatedAt: now),
    );
    Future<void> save(int minutes) async {
      now = now.add(Duration(minutes: minutes));
      note = await store.saveNote(
        note.copyWith(title: '${note.revision + 1}'),
        expectedRevision: note.revision,
      );
    }

    Future<List<int>> revisions() async => [
      for (final v in await store.listVersions('n')) v.revision,
    ];

    expect(await revisions(), isEmpty);
    await save(1);
    await save(1);
    await save(10);
    expect(await revisions(), [0]);
    await save(1);
    expect(await revisions(), [3, 0]);
    await store.keepVersion(note);
    expect(await revisions(), [3, 0], reason: 'the note still has 4');
    await save(1);
    expect(await revisions(), [4, 3, 0]);
    expect((await store.getVersion('n', 3))!.title, '3');
    expect(await store.getVersion('n', 2), isNull);
    await store.deleteNote('n');
    expect(await revisions(), isEmpty);
  });
}

import 'package:grimoire_core/grimoire_core.dart';

/// A store whose connection, room, and other devices the test controls.
final class TestStore implements LocalVaultStore {
  TestStore(Iterable<NoteDocument> notes)
    : notes = {for (final note in notes) note.id: note};

  /// What the server has.
  final Map<String, NoteDocument> notes;

  /// What only this device has.
  final Map<String, NoteDocument> unsent = {};
  final List<NoteDocument> saves = [];

  /// Why the next saves do not arrive.
  VaultUnavailableException? failure;
  bool hasNoRoom = false;
  Future<void>? gate;
  Future<void>? sendGate;
  Future<void>? deleteGate;
  Future<void>? getGate;
  VaultUnavailableException? deleteFailure;
  int _clock = 0;

  DateTime _tick() => DateTime.utc(2027, 1, 1, 0, 0, ++_clock);

  void changeElsewhere(String id, String text) {
    final note = notes[id]!;
    notes[id] = note.copyWith(
      blocks: [RichTextBlock(id: 's1', text: text)],
      revision: note.revision + 1,
      updatedAt: _tick(),
    );
  }

  @override
  int unreadableCount = 0;

  @override
  Set<String> get unsentNoteIds => unsent.keys.toSet();

  @override
  Set<String> get unstoredNoteIds => hasNoRoom ? unsentNoteIds : const {};

  @override
  Future<List<NoteDocument>> listNotes() async {
    await gate;
    return {...notes, ...unsent}.values.toList();
  }

  @override
  bool isOffline = false;

  /// Why the next [refresh] fails.
  VaultUnavailableException? refreshFailure;
  Future<void>? refreshGate;
  int refreshes = 0;

  @override
  Future<void> refresh() async {
    refreshes++;
    await refreshGate;
    if (refreshFailure case final failure?) {
      throw failure;
    }
    isOffline = false;
  }

  @override
  Future<NoteDocument?> getNote(String noteId) async {
    await getGate;
    return unsent[noteId] ?? notes[noteId];
  }

  @override
  Future<NoteDocument> saveNote(
    NoteDocument note, {
    int? expectedRevision,
  }) async {
    await gate;
    saves.add(note);
    final changed = note.copyWith(
      revision: expectedRevision == null ? 0 : expectedRevision + 1,
      updatedAt: _tick(),
    );
    if (failure case final failure?) {
      unsent[note.id] = changed;
      throw failure;
    }
    unsent.remove(note.id);
    if (expectedRevision != null &&
        (notes[note.id]?.revision != expectedRevision ||
            notes[note.id]?.updatedAt != note.updatedAt)) {
      throw _keepCopy(note);
    }
    return notes[note.id] = changed;
  }

  VaultRevisionConflictException _keepCopy(NoteDocument note) {
    final copy = NoteDocument(
      id: newBlobId(),
      title: '${note.title} (copy)',
      blocks: note.blocks,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
      deletedAt: note.deletedAt,
    );
    notes[copy.id] = copy;
    return VaultRevisionConflictException(
      noteId: note.id,
      expectedRevision: note.revision,
      actualRevision: notes[note.id]?.revision ?? -1,
      copyId: copy.id,
    );
  }

  @override
  Future<List<VaultRevisionConflictException>> sendUnsent() async {
    await sendGate;
    if (failure case final failure?) {
      throw failure;
    }
    final conflicts = <VaultRevisionConflictException>[];
    for (final note in unsent.values.toList()) {
      unsent.remove(note.id);
      if (notes[note.id] case final theirs?
          when theirs.revision >= note.revision) {
        conflicts.add(_keepCopy(note));
      } else {
        notes[note.id] = note;
      }
    }
    return conflicts;
  }

  @override
  Future<bool> deleteNote(String noteId) async {
    await deleteGate;
    if (deleteFailure ?? failure case final failure?) {
      throw failure;
    }
    if (known[noteId] case final seen? when seen != notes[noteId]?.revision) {
      known.remove(noteId);
      throw VaultRevisionConflictException(
        noteId: noteId,
        expectedRevision: seen,
        actualRevision: notes[noteId]?.revision ?? -1,
      );
    }
    return notes.remove(noteId) != null;
  }

  /// The revisions that this device knows.
  late final Map<String, int> known = {
    for (final note in notes.values) note.id: 0,
  };
}

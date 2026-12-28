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

  /// Those of [unsent] whose text is from another device: they only close it.
  final Set<String> onlyCloses = {};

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
        if (onlyCloses.remove(note.id)) {
          notes[note.id] = theirs.copyWith(excludeFromCloudAi: true);
          conflicts.add(
            VaultRevisionConflictException(
              noteId: note.id,
              expectedRevision: note.revision,
              actualRevision: theirs.revision,
            ),
          );
        } else {
          conflicts.add(_keepCopy(note));
        }
      } else {
        notes[note.id] = note;
      }
    }
    return conflicts;
  }

  @override
  Future<bool> deleteNote(String noteId, {NoteDocument? seen}) async {
    await deleteGate;
    if (deleteFailure ?? failure case final failure?) {
      throw failure;
    }
    if (notes[noteId] case final stored?
        when seen != null && seen.revision != stored.revision) {
      throw VaultRevisionConflictException(
        noteId: noteId,
        expectedRevision: seen.revision,
        actualRevision: stored.revision,
      );
    }
    return notes.remove(noteId) != null;
  }

  /// The earlier versions, by note and revision.
  final Map<String, Map<int, NoteDocument>> versions = {};

  /// Why nobody can reach the versions.
  VaultUnavailableException? versionFailure;
  Future<void>? versionGate;

  Future<void> _reachVersions() async {
    await versionGate;
    if (versionFailure case final failure?) {
      throw failure;
    }
  }

  @override
  Future<List<NoteVersion>> listVersions(String noteId) async {
    await _reachVersions();
    return [
      for (final note in (versions[noteId] ?? const {}).values)
        if (note.revision != notes[noteId]?.revision)
          NoteVersion(revision: note.revision, savedAt: note.updatedAt),
    ]..sort((a, b) => b.revision.compareTo(a.revision));
  }

  @override
  Future<NoteDocument?> getVersion(String noteId, int revision) async {
    await _reachVersions();
    return versions[noteId]?[revision];
  }

  @override
  Future<void> keepVersion(NoteDocument note) async {
    await _reachVersions();
    (versions[note.id] ??= {})[note.revision] = notes[note.id]!;
  }
}

import 'package:meta/meta.dart';

import 'note_document.dart';

/// Thrown when saving a note with an [expectedRevision] that does not match the
/// currently persisted revision in a [LocalVaultStore].
@immutable
final class VaultRevisionConflictException implements Exception {
  /// Creates a [VaultRevisionConflictException].
  const VaultRevisionConflictException({
    required this.noteId,
    required this.expectedRevision,
    required this.actualRevision,
    this.copyId,
  });

  /// Identifier of the note that experienced the conflict.
  final String noteId;

  /// Revision expected by the caller.
  final int expectedRevision;

  /// Revision currently stored (`-1` when the note does not exist).
  final int actualRevision;

  /// The new note in which the store kept what the caller wanted to save, or
  /// `null` if it is not kept anywhere.
  final String? copyId;

  @override
  String toString() =>
      'VaultRevisionConflictException(noteId: $noteId, '
      'expectedRevision: $expectedRevision, actualRevision: $actualRevision)';
}

/// Thrown when a store cannot reach what it saves to, or was refused.
///
/// What the caller wanted to save may already be there, so it saves the note
/// again until that works.
@immutable
final class VaultUnavailableException implements Exception {
  /// Creates a [VaultUnavailableException] with a [message] for the person.
  const VaultUnavailableException(this.message, {this.canRetry = true});

  /// What went wrong, in words that the person understands.
  final String message;

  /// Whether the same save can work later.
  final bool canRetry;

  @override
  String toString() => message;
}

/// An earlier version of a note, without its text.
@immutable
class const NoteVersion({
  /// The revision that the note had then.
  required final int revision,

  /// When it was saved.
  required final DateTime savedAt,
}) {
  @override
  bool operator ==(Object other) =>
      other is NoteVersion &&
      other.revision == revision &&
      other.savedAt == savedAt;

  @override
  int get hashCode => Object.hash(revision, savedAt);
}

/// Platform-neutral persistence contract for Grimoire note vaults.
abstract interface class LocalVaultStore {
  /// The notes with changes that only this device has so far.
  Set<String> get unsentNoteIds;

  /// Those of [unsentNoteIds] that closing the page would lose, because this
  /// device has no room for them either.
  Set<String> get unstoredNoteIds;

  /// How many notes are there, but cannot be read.
  int get unreadableCount;

  /// Whether the notes are those that this device had kept, because the server
  /// could not be reached. [refresh] ends that once it works.
  bool get isOffline;

  /// Tries again to save what [unsentNoteIds] names.
  ///
  /// Returns the notes that had changed elsewhere meanwhile. Whoever shows one
  /// of them has to load it again.
  Future<List<VaultRevisionConflictException>> sendUnsent();

  /// Looks for what other devices have changed.
  Future<void> refresh();

  /// Lists all notes in the vault ordered deterministically, also those in the
  /// trash.
  Future<List<NoteDocument>> listNotes();

  /// Loads a single note by [noteId], or `null` if absent.
  Future<NoteDocument?> getNote(String noteId);

  /// Saves [note], enforcing optimistic concurrency when [expectedRevision] is
  /// provided. [note] then still has the `updatedAt` of the version it changes,
  /// because two devices can both have made the same revision.
  Future<NoteDocument> saveNote(NoteDocument note, {int? expectedRevision});

  /// Deletes the note identified by [noteId] for good, returning `true` if removed.
  ///
  /// If the store knows another version than [seen], it deletes nothing and
  /// throws a [VaultRevisionConflictException].
  Future<bool> deleteNote(String noteId, {NoteDocument? seen});

  /// The earlier versions of a note that are still there, the newest first. Not
  /// every save is among them.
  ///
  /// Throws a [VaultUnavailableException] without a connection.
  Future<List<NoteVersion>> listVersions(String noteId);

  /// What a note was at [revision], or `null` if that is gone or unreadable.
  Future<NoteDocument?> getVersion(String noteId, int revision);

  /// Makes sure that [note], as it is stored now, stays as an earlier version.
  /// Throws a [VaultUnavailableException] if nobody can promise that.
  Future<void> keepVersion(NoteDocument note);
}

/// Pure-Dart in-memory [LocalVaultStore] with optimistic revision checks and
/// deterministic ordering.
final class InMemoryVaultStore implements LocalVaultStore {
  /// Creates an [InMemoryVaultStore] seeded with [initialNotes].
  InMemoryVaultStore({
    Iterable<NoteDocument> initialNotes = const [],
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    for (final note in initialNotes) {
      if (_notes.containsKey(note.id)) {
        throw ArgumentError.value(
          note.id,
          'initialNotes',
          'Duplicate NoteDocument id "${note.id}" in InMemoryVaultStore.',
        );
      }
      _notes[note.id] = note;
    }
  }

  @override
  Set<String> get unsentNoteIds => const {};

  @override
  int get unreadableCount => 0;

  @override
  bool get isOffline => false;

  @override
  Set<String> get unstoredNoteIds => const {};

  @override
  Future<List<VaultRevisionConflictException>> sendUnsent() async => const [];

  @override
  Future<void> refresh() async {}

  final Map<String, NoteDocument> _notes = {};
  final Map<String, List<NoteDocument>> _versions = {};
  final DateTime Function() _now;

  @override
  Future<List<NoteDocument>> listNotes() async {
    final sorted = _notes.values.toList()
      ..sort((a, b) {
        final timeCmp = b.updatedAt.compareTo(a.updatedAt);
        if (timeCmp != 0) {
          return timeCmp;
        }
        return a.id.compareTo(b.id);
      });
    return List.unmodifiable(sorted);
  }

  @override
  Future<NoteDocument?> getNote(String noteId) async => _notes[noteId];

  @override
  Future<NoteDocument> saveNote(
    NoteDocument note, {
    int? expectedRevision,
  }) async {
    final existing = _notes[note.id];
    if (expectedRevision != null) {
      if (existing == null) {
        throw VaultRevisionConflictException(
          noteId: note.id,
          expectedRevision: expectedRevision,
          actualRevision: -1,
        );
      }
      if (existing.revision != expectedRevision) {
        throw VaultRevisionConflictException(
          noteId: note.id,
          expectedRevision: expectedRevision,
          actualRevision: existing.revision,
        );
      }
    }

    final nowUtc = _now().toUtc();
    final effectiveUpdatedAt = existing != null && note.hasSameTextAs(existing)
        ? existing.updatedAt
        : nowUtc.isBefore(note.createdAt)
        ? note.createdAt
        : nowUtc;
    final nextRevision = existing == null
        ? note.revision
        : existing.revision + 1;
    final saved = note.copyWith(
      updatedAt: effectiveUpdatedAt,
      revision: nextRevision,
    );
    if (existing != null) {
      final last = _versions[note.id]?.last;
      if (last == null ||
          existing.updatedAt.difference(last.updatedAt) >= _versionGap) {
        await keepVersion(existing);
      }
    }
    _notes[saved.id] = saved;
    return saved;
  }

  @override
  Future<bool> deleteNote(String noteId, {NoteDocument? seen}) async {
    final stored = _notes[noteId];
    if (stored != null && seen != null && stored.revision != seen.revision) {
      throw VaultRevisionConflictException(
        noteId: noteId,
        expectedRevision: seen.revision,
        actualRevision: stored.revision,
      );
    }
    _versions.remove(noteId);
    return _notes.remove(noteId) != null;
  }

  /// How long people can write before the next version is kept.
  static const _versionGap = Duration(minutes: 10);

  @override
  Future<List<NoteVersion>> listVersions(String noteId) async => [
    for (final note in (_versions[noteId] ?? const []).reversed)
      if (note.revision != _notes[noteId]?.revision)
        NoteVersion(revision: note.revision, savedAt: note.updatedAt),
  ];

  @override
  Future<NoteDocument?> getVersion(String noteId, int revision) async =>
      (_versions[noteId] ?? const <NoteDocument>[])
          .where((note) => note.revision == revision)
          .firstOrNull;

  @override
  Future<void> keepVersion(NoteDocument note) async {
    final versions = _versions[note.id] ??= [];
    if (versions.lastOrNull?.revision != note.revision) {
      versions.add(note);
    }
  }
}

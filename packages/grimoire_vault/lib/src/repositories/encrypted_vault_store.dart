import 'dart:async';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../crypto/vault_crypto.dart';
import 'offline_copy.dart';
import 'outbox.dart';
import 'vault_repository.dart';

/// The notes of an open vault. Encrypts them before they leave the device.
///
/// A change goes into the [Outbox] first, and leaves it once the server has it.
/// Where another device was faster, both texts are kept: the other one stays,
/// and this one becomes a note of its own.
///
/// What the server confirms also goes into the [OfflineCopy]. Without a
/// connection the notes come from there.
class EncryptedVaultStore(
  final VaultKey _key,
  final VaultRepository _repository,
  final Outbox _outbox, {
  final DateTime Function() _now = DateTime.now,

  /// Called when the server says that nobody is signed in.
  final void Function()? onSignedOut,
  final OfflineCopy? _copy,

  /// Whether the vault was opened without the server, so that nobody has to
  /// wait for it again.
  final bool _opensOffline = false,
}) implements LocalVaultStore {
  final Map<String, NoteDocument> _notes = {};
  int _unreadable = 0;
  int _leftUnreadable = 0;

  /// Own saves that the caller got no answer to, so that they may still name the
  /// version before. That is no conflict, as long as `last` is what is stored.
  final Map<String, ({Set<_Version> bases, _Version last})> _own = {};

  /// Notes whose change in the outbox the server will never take.
  final Set<String> _refused = {};
  bool _isLoaded = false;
  bool _isOffline = false;

  /// Goes up with every answer that changes what the server is known to have.
  int _confirmed = 0;
  bool _isClosed = false;

  /// One change at a time, so that each builds on the one before.
  Future<void> _turn = Future.value();

  @override
  Set<String> get unsentNoteIds => _outbox.noteIds;

  @override
  Set<String> get unstoredNoteIds => _outbox.unstoredNoteIds;

  @override
  bool get isOffline => _isOffline;

  @override
  int get unreadableCount =>
      _unreadable + _leftUnreadable + _outbox.unreadableCount;

  Future<T> _inTurn<T>(Future<T> Function() run) {
    final result = _turn.then((_) {
      if (_isClosed) {
        throw const VaultUnavailableException('The vault is locked.');
      }
      return run();
    });
    _turn = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<List<NoteDocument>> listNotes() => _inTurn(() async {
    if (!_isLoaded) {
      await _load();
      _isLoaded = true;
      await _sendLeftBehind();
    }
    return List.unmodifiable(
      _notes.values.toList()..sort((a, b) {
        final byTime = b.updatedAt.compareTo(a.updatedAt);
        return byTime == 0 ? a.id.compareTo(b.id) : byTime;
      }),
    );
  });

  @override
  Future<void> refresh() async {
    // Not in turn, because a server that does not answer would keep what is
    // typed meanwhile from the outbox.
    for (var tries = 0; tries < 3; tries++) {
      final before = _confirmed;
      final answer = await _repository.fetchBlobs();
      final isTaken = await _inTurn(() async {
        final blobs = _valueOf(answer);
        if (before != _confirmed) {
          return false; // It may be from before the last save.
        }
        await _takeFromServer(blobs);
        return true;
      });
      if (isTaken) {
        return;
      }
    }
    throw const VaultUnavailableException('The notes are changing right now.');
  }

  /// Loads the notes for the first time, from the copy if it has to be.
  Future<void> _load() async {
    final answer = _opensOffline ? null : await _repository.fetchBlobs();
    if (answer case Ok(value: final blobs)) {
      await _takeFromServer(blobs);
      return;
    }
    if (answer case Err(:final error) when !isUnreachable(error)) {
      throw _explain(error);
    }
    if (await _copy?.notes(_key.vaultId) case final blobs?) {
      await _take(blobs);
      _isOffline = true;
    } else if (answer case Err(:final error)) {
      throw _explain(error);
    } else {
      await _fetch();
    }
  }

  /// Loads what the server has, and returns it.
  Future<Map<String, NoteDocument>> _fetch() async =>
      await _takeFromServer(_valueOf(await _repository.fetchBlobs()));

  Future<Map<String, NoteDocument>> _takeFromServer(
    List<EncryptedBlobEnvelope> blobs,
  ) async {
    _confirmed++;
    unawaited(_copy?.replaceNotes(_key.vaultId, blobs));
    final notes = await _take(blobs);
    _isOffline = false;
    return notes;
  }

  /// Shows [blobs] and what was not sent yet. Returns only the former.
  Future<Map<String, NoteDocument>> _take(
    List<EncryptedBlobEnvelope> blobs,
  ) async {
    final notes = <String, NoteDocument>{};
    var unreadable = 0;
    for (final blob in blobs) {
      final note = await _key.openNote(blob);
      if (note == null) {
        unreadable++;
      } else {
        notes[note.id] = note;
      }
    }
    // What this device could not send yet is newer.
    final unsent = {for (final id in _outbox.noteIds) id: _notes[id]!};
    _notes
      ..clear()
      ..addAll(notes)
      ..addAll(unsent);
    _unreadable = unreadable;
    return notes;
  }

  /// Takes over what other pages of this device could not send. It leaves their
  /// storage only once it is safe here.
  Future<void> _sendLeftBehind() async {
    _leftUnreadable = 0;
    for (final (change, forget) in _outbox.leftBehind()) {
      final id = change.sent.blobId;
      final note = await _key.openNote(change.next ?? change.sent);
      if (note == null) {
        _leftUnreadable++;
        continue;
      }
      void forgetIfSafe() {
        if (_outbox.unstoredNoteIds.isEmpty) {
          forget();
        }
      }

      if (_outbox[id] != null) {
        // Two pages have left changes of the same note.
        if (change.onlyCloses) {
          await _closeToCloudAi(id);
        } else {
          await _keepCopy(note, other: _notes[id]);
        }
        forgetIfSafe();
        continue;
      }
      _outbox[id] = change;
      _notes[id] = note;
      forgetIfSafe();
      if (_isOffline) {
        continue; // [sendUnsent] tries it later.
      }
      try {
        await _send(id);
      } on VaultRevisionConflictException {
        // Both are kept, so there is nothing to ask.
      } on VaultUnavailableException {
        // It stays in the outbox, and the notes show it.
      }
      forgetIfSafe();
    }
  }

  @override
  Future<NoteDocument?> getNote(String noteId) async => _notes[noteId];

  @override
  Future<NoteDocument> saveNote(NoteDocument note, {int? expectedRevision}) =>
      _inTurn(() async {
        final waiting = _outbox[note.id];
        final isRefused = _refused.remove(note.id);
        final unsent = isRefused ? null : waiting;
        final stored = _notes[note.id];
        final own = _own[note.id];
        final isOwn = stored != null && own?.last == _versionOf(stored);
        final base = (expectedRevision ?? note.revision, note.updatedAt);
        if (waiting == null &&
            expectedRevision != null &&
            (stored == null || base != _versionOf(stored)) &&
            !(isOwn && own!.bases.contains(base))) {
          await _reportConflict(note, stored);
        }
        final next = switch (waiting) {
          null => stored == null ? 0 : stored.revision + 1,
          final change when isRefused => change.sent.revision,
          final change => change.sent.revision + 1,
        };
        final time = _now().toUtc();
        final changed = note.copyWith(
          revision: next,
          // The time says when the text has changed, not who may read it.
          updatedAt: stored != null && note.hasSameTextAs(stored)
              ? stored.updatedAt
              : time.isBefore(note.createdAt)
              ? note.createdAt
              : time,
        );
        final sealed = await _key.sealNote(changed, revision: next);
        _outbox[note.id] = unsent == null
            ? (sent: sealed, next: null, onlyCloses: false)
            : (sent: unsent.sent, next: sealed, onlyCloses: false);
        _notes[note.id] = changed;
        _own[note.id] = (
          bases: {if (isOwn) ...own!.bases, base},
          last: _versionOf(changed),
        );
        await _send(note.id);
        _own.remove(note.id);
        return _notes[note.id]!;
      });

  /// Sends what is in the outbox for [noteId], and empties it.
  ///
  /// With [isCopy], nobody else can know the note, so whoever says that it has
  /// changed or is gone is not our server.
  ///
  /// With [isLastTry], what clashes again waits for the next time.
  Future<void> _send(
    String noteId, {
    bool isCopy = false,
    bool isLastTry = false,
  }) async {
    while (true) {
      final change = _outbox[noteId];
      if (change == null) {
        return;
      }
      switch (await _repository.saveBlob(change.sent)) {
        case Ok():
          _confirmed++;
          unawaited(_copy?.saveNote(change.sent));
          if (change.next case final next?) {
            _outbox[noteId] = (
              sent: next,
              next: null,
              onlyCloses: change.onlyCloses,
            );
          } else {
            _outbox.remove(noteId);
          }
        case Err(:final error)
            when !isCopy &&
                (error.code == .conflict || error.code == .notFound):
          // A proxy without our server behind it answers like this as well.
          // Then this fails, and the change waits.
          final theirs = await _fetch();
          if (change.onlyCloses) {
            _outbox.remove(noteId);
            await _replace(
              noteId,
              theirs[noteId],
              closes: true,
              isLastTry: isLastTry,
            );
            throw VaultRevisionConflictException(
              noteId: noteId,
              expectedRevision: change.sent.revision - 1,
              actualRevision: theirs[noteId]?.revision ?? -1,
            );
          }
          await _reportConflict(_notes[noteId]!, theirs[noteId]);
        case Err(:final error)
            when error.code == .badRequest || error.code == .validationFailed:
          // It certainly did not arrive, so what comes next takes its place.
          if (change.next == null) {
            _refused.add(noteId);
            throw _explain(error);
          }
          final revision = change.sent.revision;
          final note = _notes[noteId]!.copyWith(revision: revision);
          _notes[noteId] = note;
          if (_own[noteId] case final own?) {
            _own[noteId] = (bases: own.bases, last: _versionOf(note));
          }
          _outbox[noteId] = (
            sent: await _key.sealNote(note, revision: revision),
            next: null,
            onlyCloses: change.onlyCloses,
          );
        case Err(:final error):
          throw _explain(error);
      }
    }
  }

  static const _copyMark = ' (copy)';

  /// Keeps [note] as a new one next to [other], which somebody else has saved,
  /// and returns its id. If it cannot be sent now, it waits in the outbox.
  ///
  /// Both have much of the same text. So if one of them is closed to cloud AI,
  /// the other is from now on.
  Future<String> _keepCopy(NoteDocument note, {NoteDocument? other}) async {
    if (note.excludeFromCloudAi && other != null) {
      await _closeToCloudAi(other.id);
    }
    final copy = NoteDocument(
      id: newBlobId(),
      title: note.title.endsWith(_copyMark)
          ? note.title
          : '${note.title}$_copyMark',
      blocks: note.blocks,
      tags: note.tags,
      excludeFromCloudAi:
          note.excludeFromCloudAi || (other?.excludeFromCloudAi ?? false),
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
      deletedAt: note.deletedAt,
    );
    _outbox[copy.id] = (
      sent: await _key.sealNote(copy, revision: 0),
      next: null,
      onlyCloses: false,
    );
    _notes[copy.id] = copy;
    if (_isOffline) {
      return copy.id;
    }
    try {
      await _send(copy.id, isCopy: true);
    } on VaultUnavailableException {
      // It is safe in the outbox.
    }
    return copy.id;
  }

  /// Closes a note that somebody else has left open. That waits in the outbox
  /// like any change, and counts here at once.
  Future<void> _closeToCloudAi(String noteId) async {
    final note = _notes[noteId]!;
    if (note.excludeFromCloudAi) {
      return;
    }
    final waiting = _outbox[noteId];
    final isRefused = _refused.remove(noteId);
    final revision = switch (waiting) {
      null => note.revision + 1,
      final change when isRefused => change.sent.revision,
      final change => change.sent.revision + 1,
    };
    final closed = note.copyWith(excludeFromCloudAi: true, revision: revision);
    final sealed = await _key.sealNote(closed, revision: revision);
    final onlyCloses = waiting?.onlyCloses ?? true;
    _outbox[noteId] = waiting == null || isRefused
        ? (sent: sealed, next: null, onlyCloses: onlyCloses)
        : (sent: waiting.sent, next: sealed, onlyCloses: onlyCloses);
    _notes[noteId] = closed;
  }

  /// Puts [theirs] in the place of a note. If the note [closes], so does theirs,
  /// and the server hears of it at once if it can.
  Future<void> _replace(
    String noteId,
    NoteDocument? theirs, {
    required bool closes,
    bool isLastTry = false,
  }) async {
    if (theirs == null) {
      _notes.remove(noteId);
      return;
    }
    _notes[noteId] = theirs;
    if (!closes) {
      return;
    }
    await _closeToCloudAi(noteId);
    if (_isOffline || isLastTry) {
      return;
    }
    try {
      await _send(noteId, isLastTry: true);
    } on VaultRevisionConflictException {
      // It has changed once more. That is in its place now, and closed.
    } on VaultUnavailableException {
      // It waits in the outbox.
    }
  }

  /// Keeps [note] as a copy, puts [theirs] in its place, and tells the caller.
  Future<Never> _reportConflict(NoteDocument note, NoteDocument? theirs) async {
    final isClosed = theirs?.excludeFromCloudAi ?? false;
    final copyId = await _keepCopy(
      isClosed ? note.copyWith(excludeFromCloudAi: true) : note,
    );
    // Only now, so that the text is never in neither place.
    _outbox.replace(note.id, copyId);
    await _replace(note.id, theirs, closes: note.excludeFromCloudAi);
    throw VaultRevisionConflictException(
      noteId: note.id,
      expectedRevision: note.revision,
      actualRevision: theirs?.revision ?? -1,
      copyId: copyId,
    );
  }

  @override
  Future<List<VaultRevisionConflictException>> sendUnsent() =>
      _inTurn(() async {
        final conflicts = <VaultRevisionConflictException>[];
        for (final id in _outbox.noteIds.difference(_refused)) {
          try {
            await _send(id);
          } on VaultRevisionConflictException catch (e) {
            conflicts.add(e);
          } on VaultUnavailableException catch (e) {
            // One that is refused must not keep the others from being sent.
            // Without an answer, none will be, but the conflicts still count.
            if (e.canRetry) {
              if (conflicts.isEmpty) {
                rethrow;
              }
              break;
            }
          }
        }
        return conflicts;
      });

  @override
  Future<bool> deleteNote(String noteId, {NoteDocument? seen}) =>
      _inTurn(() async {
        // This may have loaded a newer version that nobody has looked at yet.
        if (_notes[noteId] case final stored?
            when seen != null && _versionOf(stored) != _versionOf(seen)) {
          throw VaultRevisionConflictException(
            noteId: noteId,
            expectedRevision: seen.revision,
            actualRevision: stored.revision,
          );
        }
        if (!_refused.contains(noteId)) {
          try {
            // The server may have the change already, and then a new revision. A new
            // note that is still on its way would arrive after it was deleted.
            await _send(noteId);
          } on VaultUnavailableException catch (e) {
            if (e.canRetry) {
              rethrow;
            }
          }
        }
        final note = _notes[noteId];
        if (note == null) {
          return false;
        }
        void drop() {
          _outbox.remove(noteId);
          _refused.remove(noteId);
          _notes.remove(noteId);
        }

        // The server has only the revision before one that it refused.
        final revision = _refused.contains(noteId)
            ? _outbox[noteId]!.sent.revision - 1
            : note.revision;
        if (revision < 0) {
          drop();
          return true;
        }
        switch (await _repository.deleteBlob(noteId, revision)) {
          case Ok():
            _confirmed++;
            unawaited(_copy?.removeNote(_key.vaultId, noteId));
            drop();
            // There may be room now for what was refused.
            _refused.clear();
            return true;
          case Err(:final error) when error.code == .conflict:
            drop();
            await _fetch();
            throw VaultRevisionConflictException(
              noteId: noteId,
              expectedRevision: revision,
              actualRevision: _notes[noteId]?.revision ?? -1,
            );
          case Err(:final error):
            throw _explain(error);
        }
      });

  // These do not wait for their turn, because a server that does not answer
  // would keep what is typed meanwhile from the outbox.
  @override
  Future<List<NoteVersion>> listVersions(String noteId) async {
    final found = _valueOf(await _repository.fetchVersions(noteId));
    return [
      for (final version in found)
        NoteVersion(revision: version.revision, savedAt: version.updatedAt),
    ];
  }

  @override
  Future<NoteDocument?> getVersion(String noteId, int revision) async {
    final answer = await _repository.fetchVersion(noteId, revision);
    if (answer case Err(:final error) when error.code == .notFound) {
      return null;
    }
    final blob = _valueOf(answer);
    if (_isClosed) {
      throw const VaultUnavailableException('The vault is locked.');
    }
    // The server could send another note, or another revision, than was asked.
    return blob.blobId == noteId && blob.revision == revision
        ? await _key.openNote(blob)
        : null;
  }

  @override
  Future<void> keepVersion(NoteDocument note) async {
    if (_outbox[note.id] != null) {
      throw const VaultUnavailableException('The note is not saved yet.');
    }
    switch (await _repository.keepVersion(note.id, note.revision)) {
      case Ok():
        return;
      case Err(:final error)
          when error.code == .conflict || error.code == .notFound:
        throw const VaultUnavailableException(
          'The note was changed on another device.',
        );
      case Err(:final error):
        throw _explain(error);
    }
  }

  /// Ends the use of the key, once the saves so far are done, and those that
  /// come right after one of them: text that was typed while it was on its way.
  Future<void> close() async {
    Future<void> last;
    do {
      last = _turn;
      await last;
      await Future<void>.delayed(Duration.zero);
    } while (last != _turn);
    if (!_isClosed) {
      _isClosed = true;
      _notes.clear();
      _key.destroy();
    }
  }

  T _valueOf<T>(ApiResult<T> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final error) => throw _explain(error),
  };

  VaultUnavailableException _explain(ApiError error) {
    if (error.code == .unauthorized) {
      onSignedOut?.call();
    }
    return switch (error.code) {
      .networkError ||
      .serviceUnavailable ||
      .rateLimited => const VaultUnavailableException(
        'The server cannot be reached right now.',
      ),
      .unauthorized => const VaultUnavailableException(
        'You were signed out. Sign in again to save this.',
      ),
      .badRequest || .validationFailed => const VaultUnavailableException(
        'The server refused this. The note may be too long, or there are too '
        'many notes.',
        canRetry: false,
      ),
      _ => const VaultUnavailableException('The server had a problem.'),
    };
  }
}

/// Two devices can both have made the same revision, but not at the same moment.
typedef _Version = (int revision, DateTime updatedAt);

_Version _versionOf(NoteDocument note) => (note.revision, note.updatedAt);

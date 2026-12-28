import 'dart:convert';

import 'package:grimoire_core/grimoire_core.dart';

/// Texts by name that outlive the page, as in the storage of a browser.
abstract interface class DeviceStorage {
  /// All names that start with [prefix].
  List<String> names(String prefix);

  /// The text under [name], or `null`.
  String? read(String name);

  /// Stores [text] under [name]. Returns whether there was room for it.
  bool write(String name, String text);

  /// Forgets the text under [name].
  void remove(String name);
}

/// Forgets everything with the page. For tests, and where there is no other.
final class MemoryStorage implements DeviceStorage {
  /// What is stored.
  final Map<String, String> texts = {};

  /// How many characters fit, or `null` if there is no limit.
  int? room;

  @override
  List<String> names(String prefix) => [
    for (final name in texts.keys)
      if (name.startsWith(prefix)) name,
  ];

  @override
  String? read(String name) => texts[name];

  @override
  bool write(String name, String text) {
    final used = [
      for (final MapEntry(:key, :value) in texts.entries)
        if (key != name) key.length + value.length,
    ].fold(name.length + text.length, (a, b) => a + b);
    if (room case final room? when used > room) {
      return false;
    }
    texts[name] = text;
    return true;
  }

  @override
  void remove(String name) => texts.remove(name);
}

/// Changes to one note that the server has not confirmed.
///
/// `sent` may have arrived although no answer came, so it has to be sent again
/// just as it is. `next` was never sent, and builds on `sent`.
///
/// If it `onlyCloses`, its text is not from this device: it says no more than
/// that cloud AI may not read the note. That holds for any newer text as well,
/// so nobody needs a copy of the old one.
typedef UnsentChange = ({
  EncryptedBlobEnvelope sent,
  EncryptedBlobEnvelope? next,
  bool onlyCloses,
});

/// Keeps encrypted changes on this device until the server has them, so that
/// closing the page, or a sign-in that ends, loses no text.
///
/// Each open vault has its own [_page], because two tabs share the storage.
class Outbox(
  final DeviceStorage _storage,
  final String _vaultId, {
  String? page,
}) {
  final String _page = page ?? newBlobId();
  final Map<String, UnsentChange> _changes = {};
  final Set<String> _unstored = {};

  String get _prefix => 'grimoire.outbox.$_vaultId.';

  /// The notes that this page has unsent changes of.
  Set<String> get noteIds => Set.unmodifiable(_changes.keys);

  /// Those of [noteIds] whose last change is only in the memory of this page,
  /// because the storage is full or refuses.
  Set<String> get unstoredNoteIds => Set.unmodifiable(_unstored);

  /// How many changes in the storage this version cannot read. They stay there.
  int get unreadableCount => _unreadable;
  int _unreadable = 0;

  /// The unsent change of a note, if there is one.
  UnsentChange? operator [](String noteId) => _changes[noteId];

  /// Keeps [change] instead of the one before.
  void operator []=(String noteId, UnsentChange change) {
    _changes[noteId] = change;
    _store(noteId, change);
  }

  String _name(String noteId) => '$_prefix$_page.$noteId';

  void _store(String noteId, UnsentChange change) {
    final isStored = _storage.write(
      _name(noteId),
      jsonEncode({
        'sent': change.sent.toJson(),
        'next': ?change.next?.toJson(),
        if (change.onlyCloses) 'onlyCloses': true,
      }),
    );
    isStored ? _unstored.remove(noteId) : _unstored.add(noteId);
  }

  /// Forgets the change of a note, because the server has it.
  void remove(String noteId) {
    _drop(noteId);
    _retryUnstored();
  }

  /// Forgets the change of [noteId], because the new note [copyId] has its text.
  ///
  /// If there is no room for the copy, the old change stays stored in its place:
  /// the next page then makes the copy again.
  void replace(String noteId, String copyId) {
    final isStored = !_unstored.contains(noteId);
    final text = _storage.read(_name(noteId));
    _drop(noteId);
    // The copy comes before other notes, which were never stored: the room that
    // is free now was that of its text.
    if (_unstored.contains(copyId)) {
      _store(copyId, _changes[copyId]!);
    }
    if (text != null &&
        _unstored.contains(copyId) &&
        _storage.write(_name(copyId), text) &&
        isStored) {
      _unstored.remove(copyId);
    }
    _retryUnstored();
  }

  void _drop(String noteId) {
    _changes.remove(noteId);
    _unstored.remove(noteId);
    _storage.remove(_name(noteId));
  }

  /// Stores what did not fit before, if there is room now.
  void _retryUnstored() {
    for (final id in _unstored.toList()) {
      _store(id, _changes[id]!);
    }
  }

  /// What other pages could not send, each read only when it is its turn.
  ///
  /// Such a page may still be open. So `forget` removes the change only if the
  /// page has not replaced it with a newer one meanwhile.
  Iterable<(UnsentChange, void Function() forget)> leftBehind() sync* {
    _unreadable = 0;
    for (final name in _storage.names(_prefix)) {
      if (name.startsWith('$_prefix$_page.')) {
        continue;
      }
      final text = _storage.read(name);
      if (text == null) {
        continue; // Its page has sent it by now.
      }
      final change = _decode(text);
      if (change == null) {
        _unreadable++;
        continue;
      }
      yield (
        change,
        () {
          if (_storage.read(name) == text) {
            _storage.remove(name);
          }
        },
      );
    }
  }

  /// Takes also what the server refuses, such as a note that is too long.
  static UnsentChange? _decode(String text) {
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      EncryptedBlobEnvelope read(Object? blob) =>
          EncryptedBlobEnvelope.fromJson(blob! as Map<String, Object?>);
      return (
        sent: read(json['sent']),
        next: json['next'] == null ? null : read(json['next']),
        onlyCloses: json['onlyCloses'] == true,
      );
      // Whatever is wrong with it, it is no change that could be sent.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }
}

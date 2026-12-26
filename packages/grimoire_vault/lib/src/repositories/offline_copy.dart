import 'dart:async';
import 'dart:convert';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Texts by name that outlive the page, with room for all notes of a vault.
///
/// It never throws. What it cannot keep is not there later.
abstract interface class OfflineStorage {
  /// The text under [name], or `null`.
  Future<String?> read(String name);

  /// Every text whose name starts with [prefix].
  Future<Map<String, String>> readAll(String prefix);

  /// Forgets what starts with [clear] and what [remove] names, and then stores
  /// [write]: all of it, or nothing.
  Future<void> change({
    String? clear,
    Map<String, String> write = const {},
    List<String> remove = const [],
  });
}

/// Forgets everything with the page. For tests, and where there is no other.
final class MemoryOfflineStorage implements OfflineStorage {
  /// What is stored.
  final Map<String, String> texts = {};

  @override
  Future<String?> read(String name) async => texts[name];

  @override
  Future<Map<String, String>> readAll(String prefix) async => {
    for (final MapEntry(:key, :value) in texts.entries)
      if (key.startsWith(prefix)) key: value,
  };

  @override
  Future<void> change({
    String? clear,
    Map<String, String> write = const {},
    List<String> remove = const [],
  }) async => texts
    ..removeWhere(
      (name, _) =>
          clear != null && name.startsWith(clear) || remove.contains(name),
    )
    ..addAll(write);
}

/// What the server had when this device last heard from it, so that the vault
/// opens without a connection too.
///
/// It holds the same as the server: wrapped keys and encrypted notes. So it
/// opens only with the passphrase or the recovery key. What was not sent yet is
/// in the outbox instead.
class OfflineCopy(final OfflineStorage _storage) {
  static const _keys = 'keys';
  static const _notes = 'note.';

  /// Says that the notes are complete, because a vault can be empty.
  static const _complete = 'complete';

  /// One change at a time, in the order in which the server confirmed them.
  Future<void> _turn = Future.value();

  Future<T> _inTurn<T>(Future<T> Function() run) {
    final result = _turn.then((_) => run());
    _turn = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<VaultKeysDto?> _readKeys() async =>
      switch (await _storage.read(_keys)) {
        null => null,
        final text => _decode(text, VaultKeysDto.fromJson),
      };

  /// The wrapped keys, or `null` if there is no copy.
  Future<VaultKeysDto?> keys() => _inTurn(_readKeys);

  /// Keeps [keys]. The notes of another vault are gone then, and without
  /// [keys], because the server has no vault any more, everything is.
  Future<void> saveKeys(VaultKeysDto? keys) => _inTurn(() async {
    final isSame = keys != null && (await _readKeys())?.vaultId == keys.vaultId;
    await _storage.change(
      clear: isSame ? null : '',
      write: {if (keys != null) _keys: jsonEncode(keys.toJson())},
    );
  });

  /// The encrypted notes of a vault, or `null` if there is no complete copy.
  Future<List<EncryptedBlobEnvelope>?> notes(String vaultId) =>
      _inTurn(() async {
        if (!await _isOf(vaultId) || await _storage.read(_complete) == null) {
          return null;
        }
        return [
          for (final text in (await _storage.readAll(_notes)).values)
            // The server still has one that is damaged here.
            ?_decode(text, EncryptedBlobEnvelope.fromJson),
        ];
      });

  /// Keeps [blobs] instead of all notes before.
  Future<void> replaceNotes(
    String vaultId,
    List<EncryptedBlobEnvelope> blobs,
  ) => _changeOf(
    vaultId,
    () => _storage.change(
      clear: _notes,
      write: {
        _complete: '1',
        for (final blob in blobs)
          '$_notes${blob.blobId}': jsonEncode(blob.toJson()),
      },
    ),
  );

  /// Keeps the new revision of a note.
  Future<void> saveNote(EncryptedBlobEnvelope blob) => _changeOf(
    blob.vaultId,
    () => _storage.change(
      write: {'$_notes${blob.blobId}': jsonEncode(blob.toJson())},
    ),
  );

  /// Forgets a note that was deleted.
  Future<void> removeNote(String vaultId, String noteId) =>
      _changeOf(vaultId, () => _storage.change(remove: ['$_notes$noteId']));

  /// Forgets everything, for whoever is next on this device.
  Future<void> forget() => _inTurn(() => _storage.change(clear: ''));

  /// A page that was slow must not bring back what was forgotten meanwhile.
  Future<void> _changeOf(String vaultId, Future<void> Function() change) =>
      _inTurn(() async {
        if (await _isOf(vaultId)) {
          await change();
        }
      });

  Future<bool> _isOf(String vaultId) async =>
      (await _readKeys())?.vaultId == vaultId;

  static T? _decode<T>(String text, T Function(Map<String, Object?>) read) {
    try {
      return read(jsonDecode(text) as Map<String, Object?>);
      // Whatever is wrong with it, it is no use.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }
}

/// Whether [error] says that nobody could ask the server.
bool isUnreachable(ApiError error) =>
    error.code == .networkError || error.code == .serviceUnavailable;

/// Waits for [answer] only a few seconds, because this device can go on without
/// it. A weak connection would otherwise keep people from their notes longer
/// than none.
Future<ApiResult<T>> soon<T>(Future<ApiResult<T>> answer) => answer.timeout(
  const Duration(seconds: 5),
  onTimeout: () =>
      Err(ApiError(code: .networkError, message: 'The server did not answer.')),
);

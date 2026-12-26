import 'dart:convert';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart' as endpoints;
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Reaches the encrypted vault of whoever is signed in.
abstract interface class VaultRepository {
  /// The wrapped keys, or `null` if there is no vault yet.
  Future<ApiResult<VaultKeysDto?>> fetchKeys();

  /// Sets up the vault, or replaces its keys with the next revision.
  Future<ApiResult<VaultKeysDto>> saveKeys(VaultKeysDto keys);

  /// All encrypted notes.
  Future<ApiResult<List<EncryptedBlobEnvelope>>> fetchBlobs();

  /// Stores a new note, or the next revision of one.
  Future<ApiResult<EncryptedBlobEnvelope>> saveBlob(EncryptedBlobEnvelope blob);

  /// Deletes a note that still has this [revision].
  Future<ApiResult<EmptyPayload>> deleteBlob(String blobId, int revision);
}

/// Talks to the Grimoire server.
final class ApiVaultRepository implements VaultRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiVaultRepository(this._api);

  /// Notes can be large, and the connection slow.
  static const _patience = Duration(minutes: 1);

  final ApiClient _api;

  @override
  Future<ApiResult<VaultKeysDto?>> fetchKeys() async => (await _api.call(
    getVault,
    const EmptyPayload(),
  )).map((status) => status.keys);

  @override
  Future<ApiResult<VaultKeysDto>> saveKeys(VaultKeysDto keys) =>
      _api.call(saveVaultKeys, keys);

  @override
  Future<ApiResult<List<EncryptedBlobEnvelope>>> fetchBlobs() async {
    final blobs = <EncryptedBlobEnvelope>[];
    while (true) {
      final page = await _api.call(
        listBlobs,
        ListBlobsRequest(after: blobs.lastOrNull?.blobId),
        timeout: _patience,
      );
      switch (page) {
        case Err(:final error):
          return Err(error);
        case Ok(:final value) when value.blobs.isEmpty:
          return Ok(blobs);
        case Ok(:final value):
          blobs.addAll(value.blobs);
      }
    }
  }

  @override
  Future<ApiResult<EncryptedBlobEnvelope>> saveBlob(
    EncryptedBlobEnvelope blob,
  ) => _api.call(endpoints.saveBlob, blob, timeout: _patience);

  @override
  Future<ApiResult<EmptyPayload>> deleteBlob(String blobId, int revision) =>
      _api.call(
        endpoints.deleteBlob,
        DeleteBlobRequest(blobId: blobId, revision: revision),
      );
}

/// Keeps one vault in memory, by the rules of the server. For tests and
/// previews.
final class FakeVaultRepository implements VaultRepository {
  /// The wrapped keys, or `null` before the vault is set up.
  VaultKeysDto? keys;

  /// The encrypted notes by their ids.
  final Map<String, EncryptedBlobEnvelope> blobs = {};

  /// While this is set, every call fails with it, and nothing is stored.
  ApiError? error;

  /// The next call does what it should, but its answer gets lost.
  bool losesNextAnswer = false;

  /// While this is set, only [saveBlob] fails, with [saveError].
  bool savesFail = false;

  /// See [savesFail].
  ApiErrorCode saveError = .networkError;

  /// Whether the next [saveKeys] gets no answer, and if the keys were stored.
  LostSave? keySaveFails;

  /// Whether every call after the next [saveKeys] fails.
  bool isGoneAfterKeySave = false;

  /// The keys of a [LostSave.late], for the test to put into [keys].
  VaultKeysDto? late;

  /// Runs after each [saveBlob], before its answer arrives.
  Future<void> Function()? afterSave;

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// The ids of deleted notes, which never come back.
  final Set<String> deleted = {};

  /// The most notes, as [maxBlobsPerVault] on the server.
  int mostBlobs = maxBlobsPerVault;

  Future<ApiResult<T>> _answer<T>(ApiResult<T> Function() run) async {
    if (delay case final delay?) {
      await delay;
    }
    if (error != null) {
      return Err(error!);
    }
    final answer = run();
    if (answer.isOk && losesNextAnswer) {
      losesNextAnswer = false;
      return Err(ApiError(code: .networkError, message: 'No answer.'));
    }
    return answer;
  }

  static final _conflict = ApiError(code: .conflict, message: 'Changed.');

  @override
  Future<ApiResult<VaultKeysDto?>> fetchKeys() => _answer(() => Ok(keys));

  @override
  Future<ApiResult<VaultKeysDto>> saveKeys(VaultKeysDto next) => _answer(() {
    final lost = keySaveFails;
    keySaveFails = null;
    if (isGoneAfterKeySave) {
      isGoneAfterKeySave = false;
      error = ApiError(code: .networkError, message: 'No answer.');
    }
    if (lost == .late) {
      late = next;
    }
    if (lost == .before || lost == .late) {
      return Err(ApiError(code: .networkError, message: 'No answer.'));
    }
    if (next != keys && next.revision != (keys?.revision ?? -1) + 1) {
      return Err(_conflict);
    }
    keys = next;
    return lost == .afterwards
        ? Err(ApiError(code: .networkError, message: 'No answer.'))
        : Ok(next);
  });

  @override
  Future<ApiResult<List<EncryptedBlobEnvelope>>> fetchBlobs() =>
      _answer(() => Ok(blobs.values.toList()));

  @override
  Future<ApiResult<EncryptedBlobEnvelope>> saveBlob(
    EncryptedBlobEnvelope blob,
  ) async {
    final answer = await _answer(() => _save(blob));
    await afterSave?.call();
    return answer;
  }

  ApiResult<EncryptedBlobEnvelope> _save(EncryptedBlobEnvelope blob) {
    if (savesFail) {
      return Err(ApiError(code: saveError, message: 'No.'));
    }
    if (base64Decode(blob.ciphertextBase64).length > maxBlobBytes) {
      return Err(ApiError(code: .badRequest, message: 'Too long.'));
    }
    final stored = blobs[blob.blobId];
    if (deleted.contains(blob.blobId) || stored == null && blob.revision > 0) {
      return Err(ApiError(code: .notFound, message: 'Deleted.'));
    }
    if (stored != blob && blob.revision != (stored?.revision ?? -1) + 1) {
      return Err(_conflict);
    }
    if (stored == null && blobs.length >= mostBlobs) {
      return Err(ApiError(code: .validationFailed, message: 'Too many.'));
    }
    return Ok(blobs[blob.blobId] = blob);
  }

  @override
  Future<ApiResult<EmptyPayload>> deleteBlob(String blobId, int revision) =>
      _answer(() {
        if (blobs[blobId] case final stored? when stored.revision != revision) {
          return Err(_conflict);
        }
        if (blobs.remove(blobId) != null) {
          deleted.add(blobId);
        }
        return const Ok(EmptyPayload());
      });
}

/// When the connection of a [FakeVaultRepository] breaks.
enum LostSave {
  /// Nothing has arrived.
  before,

  /// The server has stored it, but the answer got lost.
  afterwards,

  /// Nothing has arrived yet, but it is still on its way.
  late,
}

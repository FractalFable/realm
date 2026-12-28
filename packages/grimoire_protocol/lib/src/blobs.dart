import 'package:grimoire_core/grimoire_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'json_fields.dart';

/// The most bytes that one encrypted note may have.
const maxBlobBytes = 1024 * 1024;

/// The most notes that one vault may have.
const maxBlobsPerVault = 10000;

/// Decodes an envelope, and checks what only matters between a device and the
/// server: that the ids say nothing about the note, and its size.
EncryptedBlobEnvelope decodeBlob(Map<String, Object?> json) {
  final blob = EncryptedBlobEnvelope.fromJson(json);
  checkId(blob.vaultId, 'vaultId');
  checkId(blob.blobId, 'blobId');
  checkRange(blob.revision, 0, 0x7fffffff, 'revision');
  checkRange(blob.keyVersion, 1, 0x7fffffff, 'keyVersion');
  decodeBytes(
    blob.nonceBase64,
    'nonceBase64',
    min: blob.cipherSuite.nonceLength,
  );
  decodeBytes(
    blob.ciphertextBase64,
    'ciphertextBase64',
    min: 16,
    max: maxBlobBytes,
  );
  return blob;
}

/// Asks for the notes after one, in the order of their ids.
@immutable
class const ListBlobsRequest({
  /// The last id of the page before, or `null` for the first page.
  final String? after,
}) {
  /// Decodes a [ListBlobsRequest] from JSON.
  factory ListBlobsRequest.fromJson(Map<String, Object?> json) =>
      ListBlobsRequest(
        after: json['after'] == null ? null : readId(json, 'after'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'after': ?after};
}

/// Some of a vault's notes. An empty page means that there are no more.
@immutable
class BlobPageDto(List<EncryptedBlobEnvelope> blobs) {
  /// Decodes a [BlobPageDto] from JSON.
  factory BlobPageDto.fromJson(Map<String, Object?> json) => BlobPageDto([
    for (final blob in readField<List<Object?>>(json, 'blobs'))
      decodeBlob(readField({'blobs': blob}, 'blobs')),
  ]);

  /// The notes, in the order of their ids.
  final List<EncryptedBlobEnvelope> blobs = List.unmodifiable(blobs);

  /// Serializes this page to JSON.
  Map<String, Object?> toJson() => {
    'blobs': [for (final blob in blobs) blob.toJson()],
  };
}

/// Deletes a note, if it is still what the person saw.
@immutable
class const DeleteBlobRequest({
  required final String blobId,

  /// The revision that the person saw.
  required final int revision,
}) {
  /// Decodes a [DeleteBlobRequest] from JSON.
  factory DeleteBlobRequest.fromJson(Map<String, Object?> json) =>
      DeleteBlobRequest(
        blobId: readId(json, 'blobId'),
        revision: checkRange(
          readField(json, 'revision'),
          0,
          0x7fffffff,
          'revision',
        ),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'blobId': blobId, 'revision': revision};
}

/// `POST /api/v1/grimoire/blobs/list`: one page of one's own encrypted notes.
const listBlobs = Endpoint<ListBlobsRequest, BlobPageDto>.post(
  '/api/v1/grimoire/blobs/list',
  decodeRequest: ListBlobsRequest.fromJson,
  encodeRequest: _encodeList,
  decodeResponse: BlobPageDto.fromJson,
  encodeResponse: _encodePage,
);

/// `POST /api/v1/grimoire/blobs/save`: stores a new note with revision 0, or
/// the next revision of one.
///
/// Sending the same envelope again is fine, because an answer can get lost.
/// Anything else that does not follow the stored revision is a conflict, and a
/// note that was deleted is not found, whatever the revision: it never comes
/// back.
///
/// The revision before stays as an earlier version if none was kept in the ten
/// minutes before it, if it is ten minutes old, or if the new text is much
/// shorter.
const saveBlob = Endpoint<EncryptedBlobEnvelope, EncryptedBlobEnvelope>.post(
  '/api/v1/grimoire/blobs/save',
  decodeRequest: decodeBlob,
  encodeRequest: _encodeBlob,
  decodeResponse: decodeBlob,
  encodeResponse: _encodeBlob,
);

/// `POST /api/v1/grimoire/blobs/delete`: deletes a note for good, with its
/// earlier versions. Also fine if it is gone already.
const deleteBlob = Endpoint<DeleteBlobRequest, EmptyPayload>.post(
  '/api/v1/grimoire/blobs/delete',
  decodeRequest: DeleteBlobRequest.fromJson,
  encodeRequest: _encodeDelete,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeList(ListBlobsRequest value) => value.toJson();

Map<String, Object?> _encodePage(BlobPageDto value) => value.toJson();

Map<String, Object?> _encodeBlob(EncryptedBlobEnvelope value) => value.toJson();

Map<String, Object?> _encodeDelete(DeleteBlobRequest value) => value.toJson();

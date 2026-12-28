import 'package:grimoire_core/grimoire_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'blobs.dart';
import 'json_fields.dart';

/// The most earlier versions that the server keeps of one note.
const maxVersionsPerBlob = 100;

/// The most bytes that the earlier versions of one note may have together.
const maxVersionBytesPerBlob = 20 * maxBlobBytes;

/// Names a note whose earlier versions somebody wants to see.
@immutable
class const ListVersionsRequest({required final String blobId}) {
  /// Decodes a [ListVersionsRequest] from JSON.
  factory ListVersionsRequest.fromJson(Map<String, Object?> json) =>
      ListVersionsRequest(blobId: readId(json, 'blobId'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'blobId': blobId};
}

/// Names one version of a note.
@immutable
class const VersionRequest({
  required final String blobId,
  required final int revision,
}) {
  /// Decodes a [VersionRequest] from JSON.
  factory VersionRequest.fromJson(Map<String, Object?> json) => VersionRequest(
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

/// An earlier version of a note, without its text.
@immutable
class const BlobVersionDto({
  required final int revision,

  /// When the server got it.
  required final DateTime updatedAt,
}) {
  /// Decodes a [BlobVersionDto] from JSON.
  factory BlobVersionDto.fromJson(Map<String, Object?> json) {
    final time = DateTime.tryParse(readField(json, 'updatedAt'));
    if (time == null || !time.isUtc) {
      throw ArgumentError.value('(hidden)', 'updatedAt', 'Expected UTC.');
    }
    return BlobVersionDto(
      revision: checkRange(
        readField(json, 'revision'),
        0,
        0x7fffffff,
        'revision',
      ),
      updatedAt: time,
    );
  }

  /// Serializes this version to JSON.
  Map<String, Object?> toJson() => {
    'revision': revision,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is BlobVersionDto &&
      other.revision == revision &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(revision, updatedAt);
}

/// The earlier versions of a note, the newest first.
@immutable
class BlobVersionsDto(List<BlobVersionDto> versions) {
  /// Decodes a [BlobVersionsDto] from JSON.
  factory BlobVersionsDto.fromJson(Map<String, Object?> json) =>
      BlobVersionsDto([
        for (final version in readField<List<Object?>>(json, 'versions'))
          BlobVersionDto.fromJson(readField({'versions': version}, 'versions')),
      ]);

  /// The versions, without the one that the note has now.
  final List<BlobVersionDto> versions = List.unmodifiable(versions);

  /// Serializes these versions to JSON.
  Map<String, Object?> toJson() => {
    'versions': [for (final version in versions) version.toJson()],
  };
}

/// `POST /api/v1/grimoire/blobs/versions/list`: what the server still has of a
/// note from before. Nothing for a note that is not there.
///
/// It does not keep every save, see [saveBlob] and [keepVersion].
const listVersions = Endpoint<ListVersionsRequest, BlobVersionsDto>.post(
  '/api/v1/grimoire/blobs/versions/list',
  decodeRequest: ListVersionsRequest.fromJson,
  encodeRequest: _encodeList,
  decodeResponse: BlobVersionsDto.fromJson,
  encodeResponse: _encodeVersions,
);

/// `POST /api/v1/grimoire/blobs/versions/get`: one of [listVersions], as it was
/// saved. Its associated data names its own revision, so it opens like the
/// newest one.
const getVersion = Endpoint<VersionRequest, EncryptedBlobEnvelope>.post(
  '/api/v1/grimoire/blobs/versions/get',
  decodeRequest: VersionRequest.fromJson,
  encodeRequest: _encodeVersion,
  decodeResponse: decodeBlob,
  encodeResponse: _encodeBlob,
);

/// `POST /api/v1/grimoire/blobs/versions/keep`: makes sure that the revision a
/// note has now stays as an earlier version, whatever is saved next. Call it
/// before something replaces the whole text. Also fine if it is kept already.
const keepVersion = Endpoint<VersionRequest, EmptyPayload>.post(
  '/api/v1/grimoire/blobs/versions/keep',
  decodeRequest: VersionRequest.fromJson,
  encodeRequest: _encodeVersion,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeList(ListVersionsRequest value) => value.toJson();

Map<String, Object?> _encodeVersions(BlobVersionsDto value) => value.toJson();

Map<String, Object?> _encodeVersion(VersionRequest value) => value.toJson();

Map<String, Object?> _encodeBlob(EncryptedBlobEnvelope value) => value.toJson();

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:test/test.dart';

void main() {
  final id = newBlobId();

  test('requests for versions survive JSON, and need real ids', () {
    expect(
      ListVersionsRequest.fromJson(ListVersionsRequest(blobId: id).toJson())
          .blobId,
      id,
    );
    expect(
      () => ListVersionsRequest.fromJson(const {'blobId': 'title'}),
      throwsArgumentError,
    );
    final request = VersionRequest(blobId: id, revision: 3);
    final decoded = VersionRequest.fromJson(request.toJson());
    expect((decoded.blobId, decoded.revision), (id, 3));
    for (final bad in <String, Object?>{
      'blobId': 'title',
      'revision': -1,
    }.entries) {
      expect(
        () =>
            VersionRequest.fromJson({...request.toJson(), bad.key: bad.value}),
        throwsArgumentError,
        reason: bad.key,
      );
    }
  });

  test('a list of versions survives JSON', () {
    final version = BlobVersionDto(
      revision: 3,
      updatedAt: DateTime.utc(2026, 12, 28, 9),
    );
    final decoded = BlobVersionsDto.fromJson(
      BlobVersionsDto([version]).toJson(),
    );
    expect(decoded.versions, [version]);
    for (final bad in <String, Object?>{
      'revision': '3',
      'updatedAt': '2026-12-28T09:00:00',
    }.entries) {
      expect(
        () => BlobVersionsDto.fromJson({
          'versions': [
            {...version.toJson(), bad.key: bad.value},
          ],
        }),
        throwsArgumentError,
        reason: bad.key,
      );
    }
    expect(
      () => BlobVersionsDto.fromJson(const {
        'versions': [3],
      }),
      throwsArgumentError,
    );
  });
}

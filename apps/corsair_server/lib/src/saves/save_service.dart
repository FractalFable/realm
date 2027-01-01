import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'save_repository.dart';

/// Checks and keeps what accounts have for the devices of their players.
class SaveService(
  final SaveRepository _repository, {
  final int maxCount = maxSaves,
  final int maxBytes = maxSavedBytes,
  final int maxAnswerBytes = 8000000,
}) {
  /// All that [accountId] has.
  Future<ApiResult<ListSavesResponse>> list(String accountId) async =>
      Ok(ListSavesResponse(saves: await _repository.list(accountId)));

  /// The saves of [accountId] that [request] names.
  Future<ApiResult<GetSavesResponse>> get(
    String accountId,
    GetSavesRequest request,
  ) async {
    final names = request.names;
    if (names.isEmpty || names.length > maxSavesAtOnce) {
      return _refuse('Ask for 1 to $maxSavesAtOnce saves at a time.');
    }
    if (!names.every(saveNamePattern.hasMatch)) {
      return _refuse(_badName);
    }
    return Ok(
      GetSavesResponse(
        saves: await _repository.get(
          accountId,
          names,
          maxBytes: maxAnswerBytes,
        ),
      ),
    );
  }

  /// Makes the change of [request] for [accountId].
  Future<ApiResult<SaveInfoDto>> put(
    String accountId,
    PutSaveRequest request,
  ) async {
    final PutSaveRequest(:name, :base, :format, :data) = request;
    if (!saveNamePattern.hasMatch(name)) {
      return _refuse(_badName);
    }
    if (base < 0 || format < 1 || format > _maxFormat) {
      return _refuse('The save has no valid revision or format.');
    }
    if (data == null && base == 0) {
      return _refuse('There is no such save to delete.');
    }
    if (data != null && data.length > maxSaveLength) {
      return _refuse('The save is too long.');
    }
    // Postgres cannot keep it, and JSON never has it.
    if (data != null && data.contains('\u0000')) {
      return _refuse('The save has a sign that no text can have.');
    }
    return switch (await _repository.put(
      accountId,
      request,
      maxCount: maxCount,
      maxBytes: maxBytes,
    )) {
      SavePut(:final info) => Ok(info),
      SaveMoved() => Err(
        ApiError(
          code: .conflict,
          message: 'Another device has changed this meanwhile.',
        ),
      ),
      SaveTooMuch() => _refuse('Your account has no room for more.'),
    };
  }

  static const _maxFormat = 1000000;
  static const _badName = 'A save has no valid name.';

  static Err<T, ApiError> _refuse<T>(String problem) =>
      Err(ApiError(code: .validationFailed, message: problem));
}

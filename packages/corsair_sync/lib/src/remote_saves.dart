// realm-allow-unused-file: the app gets it in the next PR
import 'dart:math';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// What the account of the signed-in player keeps for all of their devices.
abstract interface class RemoteSaves {
  /// All of it, without the texts.
  Future<ApiResult<List<SaveInfoDto>>> list();

  /// The saves called [names]. Some can be missing if they are too much at once.
  Future<ApiResult<List<SaveDto>>> get(List<String> names);

  /// Changes one.
  Future<ApiResult<SaveInfoDto>> put(PutSaveRequest request);
}

/// Asks the server.
final class const ApiRemoteSaves(final ApiClient _api) implements RemoteSaves {
  /// A picture takes a while on a slow line.
  static const _patience = Duration(minutes: 1);

  @override
  Future<ApiResult<List<SaveInfoDto>>> list() async => (await _api.call(
    listSaves,
    const EmptyPayload(),
  )).map((answer) => answer.saves);

  @override
  Future<ApiResult<List<SaveDto>>> get(List<String> names) async =>
      (await _api.call(
        getSaves,
        GetSavesRequest(names: names),
        timeout: _patience,
      )).map((answer) => answer.saves);

  @override
  Future<ApiResult<SaveInfoDto>> put(PutSaveRequest request) =>
      _api.call(putSave, request, timeout: _patience);
}

/// An account in memory, which several devices can share. For tests and
/// previews.
final class FakeRemoteSaves implements RemoteSaves {
  /// What the account has, also of what is gone.
  final Map<String, SaveDto> saves = {};
  int _revision = 0;

  /// Goes back to [old], as a server does that lost what came after a backup.
  void goBackTo(Map<String, SaveDto> old) {
    saves
      ..clear()
      ..addAll(old);
    _revision = old.values.fold(0, (last, save) => max(last, save.revision));
  }

  /// What every request fails with, such as without a connection.
  ApiError? error;

  /// Called before each answer, to change something meanwhile.
  Future<void> Function(String request)? beforeAnswer;

  /// The names of the changes that arrived, in order.
  final List<String> puts = [];

  SaveInfoDto _infoOf(SaveDto save) => SaveInfoDto(
    name: save.name,
    revision: save.revision,
    format: save.format,
    size: save.data?.length,
  );

  @override
  Future<ApiResult<List<SaveInfoDto>>> list() async {
    await beforeAnswer?.call('list');
    return switch (error) {
      final error? => Err(error),
      null => Ok([for (final save in saves.values) _infoOf(save)]),
    };
  }

  @override
  Future<ApiResult<List<SaveDto>>> get(List<String> names) async {
    await beforeAnswer?.call('get');
    return switch (error) {
      final error? => Err(error),
      null => Ok([for (final name in names) ?saves[name]]),
    };
  }

  @override
  Future<ApiResult<SaveInfoDto>> put(PutSaveRequest request) async {
    await beforeAnswer?.call('put ${request.name}');
    if (error case final error?) {
      return Err(error);
    }
    final PutSaveRequest(:name, :base, :format, :data) = request;
    final before = saves[name];
    if ((before?.revision ?? 0) != base || (before?.format ?? 0) > format) {
      return Err(ApiError(code: .conflict, message: 'Another was faster.'));
    }
    if (data == null && base == 0) {
      return Err(ApiError(code: .validationFailed, message: 'No such save.'));
    }
    puts.add(name);
    return Ok(
      _infoOf(
        saves[name] = SaveDto(
          name: name,
          revision: ++_revision,
          format: format,
          data: data,
        ),
      ),
    );
  }
}

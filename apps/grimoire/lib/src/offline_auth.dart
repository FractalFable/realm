import 'dart:convert';

import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Remembers who has signed in on this device, so that they get to their locked
/// notes without a connection too.
///
/// That gives nobody more than the device holds anyway: the notes open only
/// with the passphrase, and the server still wants a session of its own. So it
/// stays when a session ends by itself, and goes when the person signs out or
/// somebody else signs in, together with the [_copy] and the
/// settings of this device.
final class OfflineAuthRepository(
  final AuthRepository _server,
  final DeviceStorage _storage,
  final OfflineCopy _copy,
) implements AuthRepository {
  static const _name = 'grimoire.session';

  /// Whether the last [resume] was answered by this device.
  bool _isOffline = false;

  /// Goes up when the person changes, so that a late answer from before brings
  /// nobody back.
  int _turn = 0;

  SessionDto? _remembered() {
    try {
      return switch (_storage.read(_name)) {
        null => null,
        final text => SessionDto.fromJson(
          jsonDecode(text) as Map<String, Object?>,
        ),
      };
      // An older version of the app may have written it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  Future<ApiResult<SessionDto>> _remember(ApiResult<SessionDto> answer) async {
    if (answer case Ok(value: final session)) {
      if (_remembered()?.accountId != session.accountId) {
        await _copy.forget();
        SealedSettings.forgetAll(_storage);
      }
      // Whoever finds the device does not need to know the address.
      final kept = session.copyWith(email: '', isElevated: false);
      _storage.write(_name, jsonEncode(kept.toJson()));
    }
    return answer;
  }

  /// Whether somebody could get to their notes now, but not sign in.
  Future<bool> needsNoSignIn() async => switch (_remembered()) {
    null => false,
    _ => switch (await soon(_server.currentSession())) {
      Err(:final error) => isUnreachable(error),
      Ok() => false,
    },
  };

  @override
  Future<ApiResult<SessionDto?>> resume() async {
    final kept = _remembered();
    final answer = kept == null
        ? await _server.resume()
        : await soon(_server.resume());
    _isOffline = false;
    switch (answer) {
      case Ok(value: final session?):
        return await _remember(Ok(session));
      case Err(:final error) when kept != null && isUnreachable(error):
        _isOffline = true;
        return Ok(kept);
      case _:
        return answer;
    }
  }

  @override
  Future<ApiResult<AuthProfile>> myProfile() async => switch (_remembered()) {
    // Nobody has to wait for the server once more.
    final kept? when _isOffline => Ok((accountId: kept.accountId, name: null)),
    _ => await _server.myProfile(),
  };

  @override
  Future<ApiResult<SessionDto>> currentSession() async {
    final before = _turn;
    final answer = await _server.currentSession();
    return before == _turn ? await _remember(answer) : answer;
  }

  @override
  Future<ApiResult<SessionDto>> signIn(SignInRequest request) async =>
      await _signedIn(await _server.signIn(request));

  @override
  Future<ApiResult<SessionDto>> completeSetup(
    CompleteSetupRequest request,
  ) async => await _signedIn(await _server.completeSetup(request));

  @override
  Future<ApiResult<SessionDto>> acceptInvite(
    AcceptInviteRequest request,
  ) async => await _signedIn(await _server.acceptInvite(request));

  Future<ApiResult<SessionDto>> _signedIn(ApiResult<SessionDto> answer) {
    if (answer.isOk) {
      _turn++;
      _isOffline = false;
    }
    return _remember(answer);
  }

  @override
  Future<ApiResult<SessionDto>> confirmPassword(
    ConfirmPasswordRequest request,
  ) => _server.confirmPassword(request);

  @override
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request) =>
      _server.changePassword(request);

  @override
  Future<ApiResult<EmptyPayload>> signOut() async {
    final answer = await _server.signOut();
    if (answer.isOk) {
      _turn++;
      _storage.remove(_name);
      SealedSettings.forgetAll(_storage);
      await _copy.forget();
      // The notes stay open until this is done, and could store one again.
      SealedSettings.forgetAll(_storage);
    }
    return answer;
  }
}

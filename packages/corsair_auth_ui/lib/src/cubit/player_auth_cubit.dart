import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/player_auth_repository.dart';
import 'player_auth_state.dart';

/// Conservative fallback configuration used if `/api/v1/corsair/config` cannot
/// be reached during bootstrap.
const _fallbackConfig = CorsairConfigDto(registrationMode: .inviteOnly);

/// Coordinates Corsair player authentication, registration, and profile edits.
class PlayerAuthCubit extends Cubit<PlayerAuthState> {
  /// Creates a cubit backed by [_repository], starting in [PlayerAuthLoading].
  PlayerAuthCubit(this._repository) : super(const PlayerAuthLoading());

  final PlayerAuthRepository _repository;

  /// Monotonic counter so stale async replies are ignored after newer actions.
  int _turn = 0;

  /// Whether a new password is on its way, which ends in a session.
  bool _isResetting = false;

  CorsairConfigDto get _currentConfig => switch (state) {
    PlayerAuthSignedOut(:final config) => config,
    PlayerAuthSignedIn(:final config) => config,
    PlayerAuthLoading() => _fallbackConfig,
  };

  bool _isStale(int turn) => isClosed || turn != _turn;

  /// Loads public Corsair config and resumes any existing player session.
  Future<void> bootstrap() async {
    final turn = ++_turn;
    emit(const PlayerAuthLoading());

    final configResult = await _repository.loadConfig();
    if (_isStale(turn)) {
      return;
    }

    final config = switch (configResult) {
      Ok(:final value) => value,
      Err(:final error) => () {
        emit(
          PlayerAuthSignedOut(
            config: _fallbackConfig,
            errorMessage: error.message,
          ),
        );
        return null;
      }(),
    };
    if (config == null) {
      return;
    }

    final sessionResult = await _repository.resumeSession();
    if (_isStale(turn)) {
      return;
    }

    switch (sessionResult) {
      case Ok(value: final session?):
        await _completeSignIn(config: config, session: session, turn: turn);
      case Ok():
        emit(PlayerAuthSignedOut(config: config));
      case Err(:final error):
        emit(PlayerAuthSignedOut(config: config, errorMessage: error.message));
    }
  }

  /// Signs the player in again if their session still goes on, for example when
  /// the app started without a connection. Otherwise nothing changes.
  Future<void> resume() async {
    final signedOut = state;
    if (signedOut is! PlayerAuthSignedOut || signedOut.busy || _isResetting) {
      return;
    }
    final turn = ++_turn;
    final session = (await _repository.resumeSession()).valueOrNull;
    if (session == null || _isStale(turn)) {
      return;
    }
    final profile = (await _repository.loadProfile()).valueOrNull;
    if (profile == null || _isStale(turn)) {
      return;
    }
    emit(
      PlayerAuthSignedIn(
        config: signedOut.config,
        session: session,
        profile: profile,
      ),
    );
  }

  /// Signs in with [email] and [password] and loads the player's profile.
  Future<void> signIn({required String email, required String password}) async {
    final turn = ++_turn;
    final config = _currentConfig;
    final normalizedEmail = normalizeEmail(email) ?? email.trim();
    emit(PlayerAuthSignedOut(config: config, busy: true));

    final result = await _repository.signIn(
      email: normalizedEmail,
      password: password,
    );
    if (_isStale(turn)) {
      return;
    }

    switch (result) {
      case Ok(value: final session):
        await _completeSignIn(config: config, session: session, turn: turn);
      case Err(:final error):
        emit(PlayerAuthSignedOut(config: config, errorMessage: error.message));
    }
  }

  /// Registers a new player account and loads their initial profile.
  ///
  /// [inviteCode] is needed, and sent, only while [RegistrationMode.inviteOnly]
  /// is active. The whole link does, too, because the Windows app cannot open it.
  Future<void> register({
    required String email,
    required String password,
    required String handle,
    String? inviteCode,
  }) async {
    final turn = ++_turn;
    final config = _currentConfig;
    final invite = switch (config.registrationMode) {
      .open => null,
      .inviteOnly => inviteCode?.trim().split('/').last ?? '',
    };
    if (invite != null && invite.isEmpty) {
      emit(
        PlayerAuthSignedOut(
          config: config,
          errorMessage:
              'You need an invite to create an account on this server.',
        ),
      );
      return;
    }

    final normalizedEmail = normalizeEmail(email) ?? email.trim();
    final trimmedHandle = handle.trim();
    emit(PlayerAuthSignedOut(config: config, busy: true));

    final result = await _repository.register(
      email: normalizedEmail,
      password: password,
      handle: trimmedHandle,
      inviteCode: invite,
    );
    if (_isStale(turn)) {
      return;
    }

    switch (result) {
      case Ok(value: final session):
        await _completeSignIn(config: config, session: session, turn: turn);
      case Err(:final error):
        emit(PlayerAuthSignedOut(config: config, errorMessage: error.message));
    }
  }

  /// Updates the signed-in player's [handle] and [avatarSeed].
  Future<void> updateProfile({
    required String handle,
    required int avatarSeed,
  }) async {
    final current = state;
    if (current is! PlayerAuthSignedIn) {
      return;
    }
    final turn = ++_turn;
    emit(
      current.copyWith(
        savingProfile: true,
        clearError: true,
        clearSuccess: true,
      ),
    );

    final result = await _repository.updateProfile(
      UpdateProfileRequest(handle: handle.trim(), avatarSeed: avatarSeed),
    );
    if (_isStale(turn)) {
      return;
    }

    switch (result) {
      case Ok(value: final updated):
        emit(
          PlayerAuthSignedIn(
            config: current.config,
            session: current.session,
            profile: updated,
            successMessage: 'Profile updated.',
          ),
        );
      case Err(:final error):
        emit(
          PlayerAuthSignedIn(
            config: current.config,
            session: current.session,
            profile: current.profile,
            errorMessage: error.message,
          ),
        );
    }
  }

  /// Replaces the signed-in player's password.
  ///
  /// The form that asks for it shows the answer. Only the end of the session,
  /// such as after too many wrong passwords, changes the state.
  Future<ApiResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final before = state;
    final result = await _repository.changePassword(
      .new(currentPassword: currentPassword, newPassword: newPassword),
    );
    final now = state;
    if (result.errorOrNull?.code == .unauthorized &&
        !isClosed &&
        before is PlayerAuthSignedIn &&
        now is PlayerAuthSignedIn &&
        identical(now.session, before.session)) {
      _turn++; // A profile that is being saved must not sign in again.
      emit(
        PlayerAuthSignedOut(
          config: now.config,
          errorMessage:
              'Your session has ended, and your password was not changed. '
              'Please sign in.',
        ),
      );
    }
    return result;
  }

  /// Sets a new password with the [token] from a reset link, and signs in.
  ///
  /// The form that asks for it shows a refusal, so that leaves the state alone.
  Future<ApiResult<void>> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    final turn = ++_turn;
    final config = _currentConfig;
    _isResetting = true;
    try {
      final result = await _repository.resetPassword(
        .new(token: token, password: newPassword),
      );
      if (result case Ok(value: final session) when !_isStale(turn)) {
        await _completeSignIn(config: config, session: session, turn: turn);
      }
      return result;
    } finally {
      _isResetting = false;
    }
  }

  /// Signs out on the server and returns to [PlayerAuthSignedOut] once
  /// confirmed.
  Future<void> signOut() async {
    final turn = ++_turn;
    final previous = state;
    final config = _currentConfig;

    final result = await _repository.signOut();
    if (_isStale(turn)) {
      return;
    }

    switch (result) {
      case Ok():
        emit(PlayerAuthSignedOut(config: config));
      case Err(:final error):
        if (previous is PlayerAuthSignedIn) {
          emit(
            previous.copyWith(
              savingProfile: false,
              errorMessage: error.message,
              clearSuccess: true,
            ),
          );
        } else {
          emit(
            PlayerAuthSignedOut(config: config, errorMessage: error.message),
          );
        }
    }
  }

  /// Clears any transient error or success message from the current state.
  void clearMessages() {
    switch (state) {
      case final PlayerAuthSignedOut signedOut
          when signedOut.errorMessage != null:
        emit(signedOut.copyWith(clearError: true));
      case final PlayerAuthSignedIn signedIn
          when signedIn.errorMessage != null || signedIn.successMessage != null:
        emit(signedIn.copyWith(clearError: true, clearSuccess: true));
      case PlayerAuthLoading() || PlayerAuthSignedOut() || PlayerAuthSignedIn():
        break;
    }
  }

  Future<void> _completeSignIn({
    required CorsairConfigDto config,
    required SessionDto session,
    required int turn,
  }) async {
    final profileResult = await _repository.loadProfile();
    if (_isStale(turn)) {
      return;
    }
    switch (profileResult) {
      case Ok(value: final profile):
        emit(
          PlayerAuthSignedIn(
            config: config,
            session: session,
            profile: profile,
          ),
        );
      case Err(:final error):
        emit(PlayerAuthSignedOut(config: config, errorMessage: error.message));
    }
  }
}

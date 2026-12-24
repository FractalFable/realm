import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Authentication and player profile state managed by `PlayerAuthCubit`.
@immutable
sealed class const PlayerAuthState();

/// Initial bootstrap state while configuration and session are loading.
@immutable
final class const PlayerAuthLoading() extends PlayerAuthState {
  @override
  bool operator ==(Object other) => other is PlayerAuthLoading;

  @override
  int get hashCode => (PlayerAuthLoading).hashCode;

  @override
  String toString() => 'PlayerAuthLoading()';
}

/// Signed-out state carrying server [config], optional [errorMessage], and
/// whether an authentication request is currently [busy].
@immutable
final class const PlayerAuthSignedOut({
  required final CorsairConfigDto config,
  final String? errorMessage,
  final bool busy = false,
}) extends PlayerAuthState {
  /// Returns a copy with selected fields replaced or cleared.
  PlayerAuthSignedOut copyWith({
    CorsairConfigDto? config,
    String? errorMessage,
    bool clearError = false,
    bool? busy,
  }) => PlayerAuthSignedOut(
    config: config ?? this.config,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    busy: busy ?? this.busy,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlayerAuthSignedOut &&
          other.config == config &&
          other.errorMessage == errorMessage &&
          other.busy == busy);

  @override
  int get hashCode => Object.hash(config, errorMessage, busy);

  @override
  String toString() =>
      'PlayerAuthSignedOut(config: $config, errorMessage: $errorMessage, '
      'busy: $busy)';
}

/// Signed-in state carrying server [config], active [session], player [profile],
/// and profile-save status or feedback messages.
@immutable
final class const PlayerAuthSignedIn({
  required final CorsairConfigDto config,
  required final SessionDto session,
  required final PlayerProfileDto profile,
  final bool savingProfile = false,
  final String? errorMessage,
  final String? successMessage,
}) extends PlayerAuthState {
  /// Returns a copy with selected fields replaced or cleared.
  PlayerAuthSignedIn copyWith({
    CorsairConfigDto? config,
    SessionDto? session,
    PlayerProfileDto? profile,
    bool? savingProfile,
    String? errorMessage,
    bool clearError = false,
    String? successMessage,
    bool clearSuccess = false,
  }) => PlayerAuthSignedIn(
    config: config ?? this.config,
    session: session ?? this.session,
    profile: profile ?? this.profile,
    savingProfile: savingProfile ?? this.savingProfile,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    successMessage: clearSuccess
        ? null
        : (successMessage ?? this.successMessage),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlayerAuthSignedIn &&
          other.config == config &&
          other.session == session &&
          other.profile == profile &&
          other.savingProfile == savingProfile &&
          other.errorMessage == errorMessage &&
          other.successMessage == successMessage);

  @override
  int get hashCode => Object.hash(
    config,
    session,
    profile,
    savingProfile,
    errorMessage,
    successMessage,
  );

  @override
  String toString() =>
      'PlayerAuthSignedIn(config: $config, session: $session, '
      'profile: $profile, savingProfile: $savingProfile, '
      'errorMessage: $errorMessage, successMessage: $successMessage)';
}

import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Self-registration payload when the server allows open player signup.
@immutable
class const RegisterPlayerRequest({
  required final String email,
  required final String password,
  required final String handle,
}) {
  /// Decodes a [RegisterPlayerRequest] from JSON.
  factory RegisterPlayerRequest.fromJson(Map<String, Object?> json) =>
      RegisterPlayerRequest(
        email: json['email']! as String,
        password: json['password']! as String,
        handle: json['handle']! as String,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'email': email,
    'password': password,
    'handle': handle,
  };

  @override
  String toString() => 'RegisterPlayerRequest(email: $email, handle: $handle)';
}

/// Non-auth player profile stored separately from `realm_auth` credentials.
@immutable
class const PlayerProfileDto({
  required final String accountId,
  required final String handle,
  required final int avatarSeed,
  required final int mmrCasual,
  required final int mmrRanked,
  required final int wins,
  required final int losses,
}) {
  /// Decodes a [PlayerProfileDto] from JSON.
  factory PlayerProfileDto.fromJson(Map<String, Object?> json) =>
      PlayerProfileDto(
        accountId: json['accountId']! as String,
        handle: json['handle']! as String,
        avatarSeed: json['avatarSeed']! as int,
        mmrCasual: json['mmrCasual']! as int,
        mmrRanked: json['mmrRanked']! as int,
        wins: json['wins']! as int,
        losses: json['losses']! as int,
      );

  /// Encodes this profile to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'handle': handle,
    'avatarSeed': avatarSeed,
    'mmrCasual': mmrCasual,
    'mmrRanked': mmrRanked,
    'wins': wins,
    'losses': losses,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlayerProfileDto &&
          other.accountId == accountId &&
          other.handle == handle &&
          other.avatarSeed == avatarSeed &&
          other.mmrCasual == mmrCasual &&
          other.mmrRanked == mmrRanked &&
          other.wins == wins &&
          other.losses == losses);

  @override
  int get hashCode => Object.hash(
    accountId,
    handle,
    avatarSeed,
    mmrCasual,
    mmrRanked,
    wins,
    losses,
  );
}

/// Request to update the signed-in player's display handle and avatar seed.
@immutable
class const UpdateProfileRequest({
  required final String handle,
  required final int avatarSeed,
}) {
  /// Decodes an [UpdateProfileRequest] from JSON.
  factory UpdateProfileRequest.fromJson(Map<String, Object?> json) =>
      UpdateProfileRequest(
        handle: json['handle']! as String,
        avatarSeed: json['avatarSeed']! as int,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'handle': handle, 'avatarSeed': avatarSeed};
}

/// Registers a new player account when `registrationMode == open`.
const registerPlayer = Endpoint<RegisterPlayerRequest, SessionDto>.post(
  '/api/v1/players/register',
  decodeRequest: RegisterPlayerRequest.fromJson,
  encodeRequest: _encodeRegister,
  decodeResponse: SessionDto.fromJson,
  encodeResponse: _encodeSession,
  requiresAuth: false,
);

/// Fetches the signed-in player's profile and ratings.
const getMyProfile = Endpoint<EmptyPayload, PlayerProfileDto>.get(
  '/api/v1/players/me',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: PlayerProfileDto.fromJson,
  encodeResponse: _encodeProfile,
);

/// Updates the signed-in player's handle and avatar seed.
const updateMyProfile = Endpoint<UpdateProfileRequest, PlayerProfileDto>.put(
  '/api/v1/players/me',
  decodeRequest: UpdateProfileRequest.fromJson,
  encodeRequest: _encodeUpdateProfile,
  decodeResponse: PlayerProfileDto.fromJson,
  encodeResponse: _encodeProfile,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeRegister(RegisterPlayerRequest v) => v.toJson();
Map<String, Object?> _encodeSession(SessionDto v) => v.toJson();
Map<String, Object?> _encodeProfile(PlayerProfileDto v) => v.toJson();
Map<String, Object?> _encodeUpdateProfile(UpdateProfileRequest v) => v.toJson();

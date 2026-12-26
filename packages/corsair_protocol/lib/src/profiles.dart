import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'rooms.dart';

/// Creates a player account. [inviteCode] is needed only while the server's
/// registration is invite-only.
@immutable
class const RegisterPlayerRequest({
  required final String email,
  required final String password,
  required final String handle,
  final String? inviteCode,
}) {
  /// Decodes a [RegisterPlayerRequest] from JSON.
  factory RegisterPlayerRequest.fromJson(Map<String, Object?> json) =>
      RegisterPlayerRequest(
        email: json['email']! as String,
        password: json['password']! as String,
        handle: json['handle']! as String,
        inviteCode: json['inviteCode'] as String?,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'email': email,
    'password': password,
    'handle': handle,
    if (inviteCode != null) 'inviteCode': inviteCode,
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

/// Single ranked or casual leaderboard row.
@immutable
class const LeaderboardEntryDto({
  required final int rank,
  required final String accountId,
  required final String handle,
  required final int avatarSeed,
  required final int mmr,
  required final int wins,
  required final int losses,
}) {
  /// Decodes a [LeaderboardEntryDto] from JSON.
  factory LeaderboardEntryDto.fromJson(Map<String, Object?> json) =>
      LeaderboardEntryDto(
        rank: json['rank']! as int,
        accountId: json['accountId']! as String,
        handle: json['handle']! as String,
        avatarSeed: json['avatarSeed']! as int,
        mmr: json['mmr']! as int,
        wins: json['wins']! as int,
        losses: json['losses']! as int,
      );

  /// Encodes this leaderboard row to JSON.
  Map<String, Object?> toJson() => {
    'rank': rank,
    'accountId': accountId,
    'handle': handle,
    'avatarSeed': avatarSeed,
    'mmr': mmr,
    'wins': wins,
    'losses': losses,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LeaderboardEntryDto &&
          other.rank == rank &&
          other.accountId == accountId &&
          other.handle == handle &&
          other.avatarSeed == avatarSeed &&
          other.mmr == mmr &&
          other.wins == wins &&
          other.losses == losses);

  @override
  int get hashCode =>
      Object.hash(rank, accountId, handle, avatarSeed, mmr, wins, losses);
}

/// Request for a page of the casual or ranked leaderboard.
@immutable
class const GetLeaderboardRequest({
  required final QueueMode mode,
  final int limit = 25,
}) {
  /// Decodes a [GetLeaderboardRequest] from JSON.
  factory GetLeaderboardRequest.fromJson(Map<String, Object?> json) =>
      GetLeaderboardRequest(
        mode: QueueMode.fromName(json['mode']! as String),
        limit: (json['limit'] as int?) ?? 25,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'mode': mode.name, 'limit': limit};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GetLeaderboardRequest &&
          other.mode == mode &&
          other.limit == limit);

  @override
  int get hashCode => Object.hash(mode, limit);
}

/// Leaderboard entries ordered by rating descending.
@immutable
class LeaderboardResponse {
  /// Creates a [LeaderboardResponse].
  LeaderboardResponse({
    required this.mode,
    required List<LeaderboardEntryDto> entries,
  }) : entries = List.unmodifiable(entries);

  /// Decodes a [LeaderboardResponse] from JSON.
  factory LeaderboardResponse.fromJson(Map<String, Object?> json) =>
      LeaderboardResponse(
        mode: QueueMode.fromName(json['mode']! as String),
        entries: [
          for (final raw in json['entries']! as List<Object?>)
            LeaderboardEntryDto.fromJson(
              Map<String, Object?>.from(raw! as Map),
            ),
        ],
      );

  /// Rating ladder category returned by this response.
  final QueueMode mode;

  /// Ordered leaderboard rows starting at rank 1.
  final List<LeaderboardEntryDto> entries;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'entries': [for (final e in entries) e.toJson()],
  };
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

/// Fetches the top players ordered by rating for the requested [QueueMode].
const getLeaderboard =
    Endpoint<GetLeaderboardRequest, LeaderboardResponse>.post(
      '/api/v1/leaderboard',
      decodeRequest: GetLeaderboardRequest.fromJson,
      encodeRequest: _encodeGetLeaderboard,
      decodeResponse: LeaderboardResponse.fromJson,
      encodeResponse: _encodeLeaderboard,
    );

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeRegister(RegisterPlayerRequest v) => v.toJson();
Map<String, Object?> _encodeSession(SessionDto v) => v.toJson();
Map<String, Object?> _encodeProfile(PlayerProfileDto v) => v.toJson();
Map<String, Object?> _encodeUpdateProfile(UpdateProfileRequest v) => v.toJson();
Map<String, Object?> _encodeGetLeaderboard(GetLeaderboardRequest v) =>
    v.toJson();
Map<String, Object?> _encodeLeaderboard(LeaderboardResponse v) => v.toJson();

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../auth/player_registration_service.dart';
import 'profile_repository.dart';

/// Application service for player profiles and ratings.
class ProfileService(final ProfileRepository _repository) {
  /// Returns the player's profile, creating a default profile if absent.
  Future<PlayerProfileDto> getOrCreateProfile({
    required String accountId,
    required String email,
  }) => _repository.getOrCreate(accountId, fallbackEmail: email);

  /// Resolves handles for [accountIds].
  Future<Map<String, String>> findHandles(Iterable<String> accountIds) =>
      _repository.findHandles(accountIds);

  /// Returns the leaderboard for `request.mode`, clamped to `1..100` entries.
  Future<LeaderboardResponse> getLeaderboard(
    GetLeaderboardRequest request,
  ) async => LeaderboardResponse(
    mode: request.mode,
    entries: await _repository.listLeaderboard(
      request.mode,
      limit: request.limit,
    ),
  );

  /// Updates the signed-in player's handle and avatar seed.
  Future<ApiResult<PlayerProfileDto>> updateProfile({
    required String accountId,
    required String email,
    required UpdateProfileRequest request,
  }) async {
    final handle = normalizeHandle(request.handle);
    if (handle == null) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Handle must be 3 to 24 letters, digits, spaces, _ or -.',
          fieldErrors: const {'handle': 'invalid'},
        ),
      );
    }
    if (request.avatarSeed < 0) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Avatar seed must be non-negative.',
          fieldErrors: const {'avatarSeed': 'invalid'},
        ),
      );
    }
    await _repository.getOrCreate(accountId, fallbackEmail: email);
    final updated = await _repository.updateProfile(
      accountId,
      handle: handle,
      avatarSeed: request.avatarSeed,
    );
    if (updated == null) {
      return Err(
        ApiError(
          code: .conflict,
          message: 'That handle is already taken.',
          fieldErrors: const {'handle': 'taken'},
        ),
      );
    }
    return Ok(updated);
  }

  /// Applies win/loss counters and Elo adjustments after a completed match.
  Future<void> recordMatchOutcome({
    required String winnerAccountId,
    required String loserAccountId,
    required String mode,
  }) => _repository.recordMatchOutcome(
    winnerAccountId: winnerAccountId,
    loserAccountId: loserAccountId,
    mode: mode,
  );
}

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_protocol/corsair_protocol.dart' as corsair;
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart' as realm;

/// Loads Corsair auth configuration, manages player sessions, and reads or
/// updates the signed-in player's profile.
abstract interface class PlayerAuthRepository {
  /// Fetches public Corsair runtime settings (including registration mode).
  Future<ApiResult<CorsairConfigDto>> loadConfig();

  /// Resumes the current player session, returning `null` if signed out.
  Future<ApiResult<SessionDto?>> resumeSession();

  /// Signs an existing player in with [email] and [password].
  Future<ApiResult<SessionDto>> signIn({
    required String email,
    required String password,
  });

  /// Creates a new player account and signs them in.
  ///
  /// [inviteCode] is needed while the server's registration is invite-only.
  Future<ApiResult<SessionDto>> register({
    required String email,
    required String password,
    required String handle,
    String? inviteCode,
  });

  /// Ends the active player session on the server.
  Future<ApiResult<EmptyPayload>> signOut();

  /// Loads the signed-in player's profile and ratings.
  Future<ApiResult<PlayerProfileDto>> loadProfile();

  /// Updates the signed-in player's display handle and avatar seed.
  Future<ApiResult<PlayerProfileDto>> updateProfile(
    UpdateProfileRequest request,
  );

  /// Replaces the signed-in player's password, which ends their other sessions.
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request);

  /// Sets a new password with the token from a reset link, and signs the player
  /// in.
  Future<ApiResult<SessionDto>> resetPassword(AcceptInviteRequest request);
}

/// Network-backed [PlayerAuthRepository] talking to Realm and Corsair
/// endpoints through [ApiClient].
final class const ApiPlayerAuthRepository(final ApiClient _api)
    implements PlayerAuthRepository {
  @override
  Future<ApiResult<CorsairConfigDto>> loadConfig() =>
      _api.call(corsair.getCorsairConfig, const EmptyPayload());

  @override
  Future<ApiResult<SessionDto?>> resumeSession() async => (await _api.call(
    realm.resumeSession,
    const EmptyPayload(),
  )).map((resumed) => resumed.session);

  @override
  Future<ApiResult<SessionDto>> signIn({
    required String email,
    required String password,
  }) =>
      _api.call(realm.signIn, SignInRequest(email: email, password: password));

  @override
  Future<ApiResult<SessionDto>> register({
    required String email,
    required String password,
    required String handle,
    String? inviteCode,
  }) => _api.call(
    corsair.registerPlayer,
    RegisterPlayerRequest(
      email: email,
      password: password,
      handle: handle,
      inviteCode: inviteCode,
    ),
  );

  @override
  Future<ApiResult<EmptyPayload>> signOut() =>
      _api.call(realm.signOut, const EmptyPayload());

  @override
  Future<ApiResult<PlayerProfileDto>> loadProfile() =>
      _api.call(corsair.getMyProfile, const EmptyPayload());

  @override
  Future<ApiResult<PlayerProfileDto>> updateProfile(
    UpdateProfileRequest request,
  ) => _api.call(corsair.updateMyProfile, request);

  @override
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request) =>
      _api.call(realm.changePassword, request);

  @override
  Future<ApiResult<SessionDto>> resetPassword(AcceptInviteRequest request) =>
      _api.call(realm.acceptInvite, request);
}

/// In-memory [PlayerAuthRepository] for offline mode, previews, and tests.
final class FakePlayerAuthRepository implements PlayerAuthRepository {
  /// Creates an in-memory repository with optional starting [config],
  /// [session], and [profile].
  FakePlayerAuthRepository({
    this.config = const CorsairConfigDto(registrationMode: .open),
    this.session,
    this.profile,
  });

  /// Runtime config returned by [loadConfig].
  CorsairConfigDto config;

  /// Currently active session, or `null` when signed out.
  SessionDto? session;

  /// Currently stored profile, or `null` to derive one on demand.
  PlayerProfileDto? profile;

  /// Queued errors returned on the next call to a matching method name.
  final Map<String, List<ApiError>> errors = {};

  /// Recorded non-secret call audit entries as `(methodName, metadata)`.
  final List<(String, Map<String, Object?>)> calls = [];

  /// Optional delay awaited before each response, useful for testing busy UI.
  Future<void>? delay;

  Future<ApiResult<T>> _answer<T>(
    String method,
    ApiResult<T> Function() respond, [
    Map<String, Object?> metadata = const {},
  ]) async {
    calls.add((method, metadata));
    final queuedError = switch (errors[method]) {
      final list? when list.isNotEmpty => list.removeAt(0),
      _ => null,
    };
    if (delay case final pending?) {
      await pending;
    }
    if (queuedError != null) {
      return Err(queuedError);
    }
    return respond();
  }

  PlayerProfileDto _ensureProfile(SessionDto activeSession, {String? handle}) {
    final existing = profile;
    if (existing != null &&
        existing.accountId == activeSession.accountId &&
        handle == null) {
      return existing;
    }
    final resolvedHandle = handle ?? _defaultHandle(activeSession.email);
    final created = PlayerProfileDto(
      accountId: activeSession.accountId,
      handle: resolvedHandle,
      avatarSeed: existing?.avatarSeed ?? 1,
      mmrCasual: existing?.mmrCasual ?? 1000,
      mmrRanked: existing?.mmrRanked ?? 1000,
      wins: existing?.wins ?? 0,
      losses: existing?.losses ?? 0,
    );
    profile = created;
    return created;
  }

  String _defaultHandle(String email) {
    final localPart = email.split('@').first.trim();
    if (localPart.length >= 3 && localPart.length <= 24) {
      return localPart;
    }
    if (localPart.length > 24) {
      return localPart.substring(0, 24);
    }
    return 'Player';
  }

  @override
  Future<ApiResult<CorsairConfigDto>> loadConfig() =>
      _answer('loadConfig', () => Ok(config));

  @override
  Future<ApiResult<SessionDto?>> resumeSession() =>
      _answer('resumeSession', () => Ok(session));

  @override
  Future<ApiResult<SessionDto>> signIn({
    required String email,
    required String password,
  }) => _answer('signIn', () {
    final active =
        session ??
        SessionDto(
          accountId: 'player-${email.hashCode.abs()}',
          email: email,
          role: .member,
          idleMinutes: 60,
        );
    session = active;
    _ensureProfile(active);
    return Ok(active);
  }, {'email': email});

  @override
  Future<ApiResult<SessionDto>> register({
    required String email,
    required String password,
    required String handle,
    String? inviteCode,
  }) => _answer('register', () {
    if (config.registrationMode != .open && inviteCode == null) {
      return Err(
        ApiError(
          code: .forbidden,
          message: 'You need an invite to create an account on this server.',
        ),
      );
    }
    final created = SessionDto(
      accountId: 'player-${email.hashCode.abs()}',
      email: email,
      role: .member,
      idleMinutes: 60,
    );
    session = created;
    _ensureProfile(created, handle: handle);
    return Ok(created);
  }, {'email': email, 'handle': handle, 'inviteCode': ?inviteCode});

  @override
  Future<ApiResult<EmptyPayload>> signOut() => _answer('signOut', () {
    session = null;
    return const Ok(EmptyPayload());
  });

  @override
  Future<ApiResult<PlayerProfileDto>> loadProfile() =>
      _answer('loadProfile', () {
        final active = session;
        if (active == null) {
          return Err(ApiError(code: .unauthorized, message: 'Please sign in.'));
        }
        return Ok(_ensureProfile(active));
      });

  @override
  Future<ApiResult<PlayerProfileDto>> updateProfile(
    UpdateProfileRequest request,
  ) => _answer('updateProfile', () {
    final active = session;
    if (active == null) {
      return Err(ApiError(code: .unauthorized, message: 'Please sign in.'));
    }
    final current = _ensureProfile(active);
    final updated = PlayerProfileDto(
      accountId: current.accountId,
      handle: request.handle,
      avatarSeed: request.avatarSeed,
      mmrCasual: current.mmrCasual,
      mmrRanked: current.mmrRanked,
      wins: current.wins,
      losses: current.losses,
    );
    profile = updated;
    return Ok(updated);
  }, request.toJson());

  @override
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request) =>
      _answer('changePassword', () {
        final active = session;
        return active == null
            ? Err(ApiError(code: .unauthorized, message: 'Please sign in.'))
            : Ok(active);
      });

  @override
  Future<ApiResult<SessionDto>> resetPassword(AcceptInviteRequest request) =>
      _answer('resetPassword', () {
        final active = SessionDto(
          accountId: profile?.accountId ?? 'player-reset',
          email: 'player@example.com',
          role: .member,
          idleMinutes: 60,
        );
        session = active;
        return Ok(active);
      });
}

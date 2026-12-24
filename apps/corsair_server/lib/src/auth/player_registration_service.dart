import 'dart:convert';
import 'dart:math';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';

/// Validates and normalizes a player display handle (3-24 characters).
String? normalizeHandle(String input) {
  final trimmed = input.trim();
  if (trimmed.length < 3 || trimmed.length > 24) {
    return null;
  }
  if (!_handlePattern.hasMatch(trimmed)) {
    return null;
  }
  return trimmed;
}

final _handlePattern = RegExp(r'^[A-Za-z0-9 _-]+$');

/// Self-registration service for open Corsair servers.
///
/// Atomically creates a `realm_auth` member account plus its `player_profiles`
/// row, then issues a fresh session and device token.
class PlayerRegistrationService(
  final Pool<void> _pool,
  final AuthRepository _authRepository, {
  required final RegistrationMode registrationMode,
  final PasswordHasher hasher = const PasswordHasher(),
  HashQueue? hashes,
  final DateTime Function() clock = DateTime.now,
}) {
  final HashQueue _hashes = hashes ?? HashQueue();
  late final RateLimiter _perAddress = RateLimiter(
    maxRequests: 15,
    window: const Duration(minutes: 10),
    clock: clock,
  );
  late final AttemptLimiter _attempts = AttemptLimiter(clock: clock);

  /// Registers a new member account and starts its first session.
  Future<ApiResult<NewSession>> register({
    required String email,
    required String password,
    required String handle,
    required String client,
    String? deviceToken,
  }) async {
    if (registrationMode != .open) {
      return Err(
        ApiError(
          code: .forbidden,
          message: 'Open registration is disabled on this server.',
        ),
      );
    }

    if (!_perAddress.allowKey(client)) {
      return Err(_tooMany);
    }
    final attempt = _attempts.begin('register $client');
    if (attempt == null) {
      return Err(_tooMany);
    }

    final normalizedEmail = normalizeEmail(email);
    if (normalizedEmail == null) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Enter a valid email address.',
          fieldErrors: const {'email': 'invalid'},
        ),
      );
    }

    final normalizedHandle = normalizeHandle(handle);
    if (normalizedHandle == null) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Handle must be 3 to 24 letters, digits, spaces, _ or -.',
          fieldErrors: const {'handle': 'invalid'},
        ),
      );
    }

    final passwordProblem = checkNewPassword(password, email: normalizedEmail);
    if (passwordProblem != null) {
      return Err(refusedPassword(passwordProblem, field: 'password'));
    }

    final String passwordHash;
    try {
      passwordHash = await _hashes.run(
        () => hasher.hash(password),
        client: client,
      );
    } on ServerBusyException {
      attempt.cancel();
      return Err(_busy);
    }

    final Account created;
    try {
      created = await _pool.runTx((tx) async {
        final accountRows = await tx.execute(
          Sql.named('''
INSERT INTO accounts (email, role, password_hash)
VALUES (@email, 'member', @passwordHash)
ON CONFLICT (email) DO NOTHING
RETURNING id::text'''),
          parameters: {'email': normalizedEmail, 'passwordHash': passwordHash},
        );
        if (accountRows.isEmpty) {
          throw const _ConflictError('email', 'That email is already in use.');
        }
        final accountId = accountRows.single[0]! as String;
        final seed = Random.secure().nextInt(1 << 30) + 1;
        final profileRows = await tx.execute(
          Sql.named('''
INSERT INTO player_profiles (account_id, handle, avatar_seed)
VALUES (@accountId:uuid, @handle, @avatarSeed)
ON CONFLICT ((lower(handle))) DO NOTHING
RETURNING account_id'''),
          parameters: {
            'accountId': accountId,
            'handle': normalizedHandle,
            'avatarSeed': seed,
          },
        );
        if (profileRows.isEmpty) {
          throw const _ConflictError('handle', 'That handle is already taken.');
        }
        return Account(
          id: accountId,
          email: normalizedEmail,
          role: .member,
          passwordHash: passwordHash,
          isDisabled: false,
        );
      });
    } on _ConflictError catch (e) {
      return Err(
        ApiError(
          code: .conflict,
          message: e.message,
          fieldErrors: {e.field: 'taken'},
        ),
      );
    }

    final now = clock();
    final device = await _resolveDevice(deviceToken, now);
    final sessionToken = _newSecretToken();
    final idHash = hashSecretToken(sessionToken);
    final started = await _authRepository.createSession(
      created,
      idHash: idHash,
      deviceHash: hashSecretToken(device),
      now: now,
      expiresAt: now.add(AuthService.sessionLength),
      deviceExpiresAt: now.add(AuthService.deviceMemory),
    );
    final session = started
        ? await _authRepository.useSession(idHash, now)
        : null;
    if (session == null) {
      return Err(sessionEnded);
    }
    attempt.succeed();
    return Ok(
      NewSession(session: session, token: sessionToken, deviceToken: device),
    );
  }

  Future<String> _resolveDevice(String? deviceToken, DateTime now) async {
    if (deviceToken == null) {
      return _newSecretToken();
    }
    final accounts = await _authRepository.accountsOnDevice(
      hashSecretToken(deviceToken),
      now,
    );
    return accounts.isEmpty ? _newSecretToken() : deviceToken;
  }
}

String _newSecretToken() {
  final random = Random.secure();
  final bytes = List<int>.generate(32, (_) => random.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

class const _ConflictError(final String field, final String message)
    implements Exception;

final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many registration attempts. Try again later.',
);

final _busy = ApiError(
  code: .serviceUnavailable,
  message: 'The server is busy. Try again in a moment.',
);

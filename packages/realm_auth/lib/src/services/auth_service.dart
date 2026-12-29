import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';

import '../crypto/password_hasher.dart';
import '../crypto/secret_token.dart';
import '../repositories/auth_repository.dart';
import '../repositories/one_time_token_repository.dart';
import 'account_service.dart' show invalidEmail;
import 'attempt_limiter.dart';
import 'hash_queue.dart';

/// A session that just started, with the secrets for the browser's cookies.
@immutable
class const NewSession({
  required final SessionDto session,
  required final String token,
  required final String deviceToken,
});

/// The session that a request belongs to.
@immutable
class const CurrentSession(final Uint8List idHash, final SessionDto details);

/// Signs people in and out, by the rules in `docs/ARCHITECTURE.md` §12.
class AuthService(
  final AuthRepository _repository,
  final OneTimeTokenRepository _links, {
  final PasswordHasher _hasher = const PasswordHasher(),
  HashQueue? hashes,
  final DateTime Function() _clock = DateTime.now,

  /// How long a session lasts, however much it is used.
  final Duration sessionLength = const Duration(hours: 12),
}) {
  /// How long a browser is remembered after its last sign-in.
  static const deviceMemory = Duration(days: 180);

  /// How long a setup link works.
  static const setupLife = Duration(hours: 1);

  final HashQueue _hashes = hashes ?? HashQueue();
  late final AttemptLimiter _failures = AttemptLimiter(clock: _clock);

  /// Everyone on the venue's Wi-Fi shares one address, guests included, so
  /// browsers that are known have a limit of their own.
  late final RateLimiter _perAddress = RateLimiter(
    maxRequests: 30,
    clock: _clock,
  );
  late final RateLimiter _perDevice = RateLimiter(
    maxRequests: 10,
    clock: _clock,
  );

  /// Starts a session if [password] is right.
  ///
  /// [client] is the address of the caller, and [deviceToken] is what an
  /// earlier sign-in gave this browser. The answer does not tell whether the
  /// account exists.
  Future<ApiResult<NewSession>> signIn({
    required String email,
    required String password,
    required String client,
    String? deviceToken,
  }) async {
    final address = normalizeEmail(email);
    final account = address == null
        ? null
        : await _repository.findByEmail(address);
    final (:device, :accounts) = await _recognize(deviceToken);
    final known = account != null && accounts.contains(account.id);
    final counter = known ? _deviceCounter(device, account) : 'email $address';
    if (!(known
        ? _perDevice.allowKey(counter)
        : _perAddress.allowKey(client))) {
      return Err(_tooMany);
    }
    if (address == null || password.runes.length > maxPasswordLength) {
      return Err(_wrong);
    }

    final attempt = _failures.begin(counter);
    if (attempt == null) {
      return Err(_tooMany);
    }
    final stored = account == null || account.isDisabled
        ? null
        : account.passwordHash;
    final bool isRight;
    try {
      isRight = await _hashes.run(
        () => _hasher.verify(password, stored),
        client: known ? null : client,
      );
    } on Object catch (e) {
      attempt.cancel();
      if (e is ServerBusyException) {
        return Err(_busy);
      }
      rethrow;
    }
    if (!isRight) {
      return Err(_wrong);
    }

    final started = await _start(account!, device);
    if (started == null) {
      return Err(_wrong);
    }
    attempt.succeed();
    await _renewHash(account, password);
    return Ok(started);
  }

  /// The token for this browser, and the ids of the accounts that signed in
  /// with it before.
  ///
  /// A shared tablet keeps its token. One that the server never gave out is
  /// replaced.
  Future<({String device, Set<String> accounts})> _recognize(
    String? deviceToken,
  ) async {
    final accounts = deviceToken == null
        ? const <String>{}
        : await _repository.accountsOnDevice(
            hashSecretToken(deviceToken),
            _clock(),
          );
    return (
      device: accounts.isEmpty ? newSecretToken() : deviceToken!,
      accounts: accounts,
    );
  }

  /// Starts a session, unless [account] has changed since it was read.
  Future<NewSession?> _start(Account account, String device) async {
    final token = newSecretToken();
    final idHash = hashSecretToken(token);
    final now = _clock();
    final started = await _repository.createSession(
      account,
      idHash: idHash,
      deviceHash: hashSecretToken(device),
      now: now,
      expiresAt: now.add(sessionLength),
      deviceExpiresAt: now.add(deviceMemory),
    );
    final session = started ? await _repository.useSession(idHash, now) : null;
    if (session == null) {
      return null;
    }
    // From now on this browser is known. Failures from before do not matter.
    _failures.clear(_deviceCounter(device, account));
    return NewSession(session: session, token: token, deviceToken: device);
  }

  static String _deviceCounter(String device, Account account) =>
      'device $device ${account.id}';

  /// Moves an old hash to today's cost, now that the password is known.
  Future<void> _renewHash(Account account, String password) async {
    final old = account.passwordHash!;
    try {
      if (!_hasher.needsRehash(old)) {
        return;
      }
      final renewed = await _hashes.run(() => _hasher.hash(password));
      await _repository.updateHash(account.id, old, renewed);
    } on Object catch (e) {
      // The person is signed in already, and the next sign-in tries again.
      stderr.writeln('Could not renew a password hash: ${e.runtimeType}');
    }
  }

  /// Ends the session with this [token], if there is one.
  Future<void> signOut(String token) =>
      _repository.endSession(hashSecretToken(token));

  /// The session with this [token], or `null` if it has ended. This counts as
  /// use of the session, unless the app asks [inBackground], and with [asAdmin]
  /// as use of the confirmed password too.
  Future<CurrentSession?> resume(
    String token, {
    bool asAdmin = false,
    bool inBackground = false,
  }) async {
    final idHash = hashSecretToken(token);
    final session = await _repository.useSession(
      idHash,
      _clock(),
      asAdmin: asAdmin,
      inBackground: inBackground,
    );
    return session == null ? null : CurrentSession(idHash, session);
  }

  /// Whether [session] has not ended since. It does not count as use of it.
  /// For connections that stay open, which cannot show their token again.
  Future<bool> isStillOpen(CurrentSession session) async =>
      await _repository.useSession(
        session.idHash,
        _clock(),
        inBackground: true,
      ) !=
      null;

  /// A new token for the link that creates the first admin, or `null` if there
  /// is an admin already. It works once, for [setupLife], and replaces the
  /// previous one.
  Future<String?> newSetupToken() async {
    final token = newSecretToken();
    final created = await _links.createSetup(
      hashSecretToken(token),
      _clock().add(setupLife),
    );
    return created ? token : null;
  }

  /// Takes the password and every session from all admins, and returns a new
  /// setup token. Only for someone with access to the server itself.
  Future<String> resetAdmins() async {
    final token = newSecretToken();
    await _links.resetAdmins(hashSecretToken(token), _clock().add(setupLife));
    return token;
  }

  /// Creates the first admin with a token from [newSetupToken] and signs them
  /// in.
  Future<ApiResult<NewSession>> completeSetup({
    required String token,
    required String email,
    required String password,
    String? deviceToken,
  }) async {
    final tokenHash = hashSecretToken(token);
    // First, so that only the holder of a link can make the server hash. Nobody
    // can guess a token, so there is no limit on trying.
    if (!await _links.isSetupValid(tokenHash, _clock())) {
      return Err(_linkEnded);
    }
    final address = normalizeEmail(email);
    if (address == null) {
      return Err(invalidEmail);
    }
    final problem = checkNewPassword(password, email: address);
    if (problem != null) {
      return Err(refusedPassword(problem, field: 'password'));
    }
    final String hash;
    try {
      hash = await _hashes.run(() => _hasher.hash(password));
    } on ServerBusyException {
      return Err(_busy);
    }
    final account = await _links.completeSetup(
      tokenHash,
      email: address,
      passwordHash: hash,
      now: _clock(),
    );
    return account == null
        ? Err(_linkEnded)
        : await enter(account, deviceToken: deviceToken);
  }

  /// Sets the first password of an invited account and signs the person in.
  Future<ApiResult<NewSession>> acceptInvite({
    required String token,
    required String password,
    String? deviceToken,
  }) async {
    final tokenHash = hashSecretToken(token);
    // First, for the same reason as in completeSetup.
    final email = await _links.findInvited(tokenHash, _clock());
    if (email == null) {
      return Err(_linkEnded);
    }
    final problem = checkNewPassword(password, email: email);
    if (problem != null) {
      return Err(refusedPassword(problem, field: 'password'));
    }
    final String hash;
    try {
      hash = await _hashes.run(() => _hasher.hash(password));
    } on ServerBusyException {
      return Err(_busy);
    }
    final account = await _links.acceptInvite(
      tokenHash,
      passwordHash: hash,
      now: _clock(),
    );
    return account == null
        ? Err(_linkEnded)
        : await enter(account, deviceToken: deviceToken);
  }

  /// Signs in to an [account] without asking for its password.
  ///
  /// Only for whoever has just created it, such as by registering, or has just
  /// used a one-time link for it. [deviceToken] is as in [signIn].
  Future<ApiResult<NewSession>> enter(
    Account account, {
    String? deviceToken,
  }) async {
    // Whoever tried to guess the old password no longer matters.
    _failures.clear('email ${account.email}');
    final (:device, accounts: _) = await _recognize(deviceToken);
    final started = await _start(account, device);
    return started == null ? Err(sessionEnded) : Ok(started);
  }

  /// Lets an admin manage accounts, if [password] is right.
  Future<ApiResult<SessionDto>> confirmPassword(
    CurrentSession current,
    String password,
  ) async {
    switch (await _checkPassword(current, password, field: 'password')) {
      case Err(:final error):
        return Err(error);
      case Ok(value: final hash):
        final done = await _repository.elevate(current.idHash, hash, _clock());
        return done
            ? Ok(current.details.copyWith(isElevated: true))
            : Err(sessionEnded);
    }
  }

  /// Replaces the password, and ends the account's other sessions.
  Future<ApiResult<SessionDto>> changePassword(
    CurrentSession current, {
    required String currentPassword,
    required String newPassword,
  }) async {
    final SessionDto(:accountId, :email) = current.details;
    final problem = checkNewPassword(newPassword, email: email);
    if (problem != null) {
      return Err(refusedPassword(problem, field: 'newPassword'));
    }
    switch (await _checkPassword(
      current,
      currentPassword,
      field: 'currentPassword',
    )) {
      case Err(:final error):
        return Err(error);
      case Ok(value: final old):
        final String hash;
        try {
          hash = await _hashes.run(() => _hasher.hash(newPassword));
        } on ServerBusyException {
          return Err(_busy);
        }
        final done = await _repository.changePassword(
          accountId,
          from: old,
          to: hash,
          keep: current.idHash,
        );
        return done ? Ok(current.details) : Err(sessionEnded);
    }
  }

  /// Returns the stored hash if [password] is right.
  ///
  /// Failures count per session, not per account, so that nobody outside can
  /// use them up. The fifth in a row ends the session.
  Future<ApiResult<String>> _checkPassword(
    CurrentSession current,
    String password, {
    required String field,
  }) async {
    final wrong = ApiError(
      code: .validationFailed,
      message: 'The password is wrong.',
      fieldErrors: {field: 'wrong'},
    );
    if (password.runes.length > maxPasswordLength) {
      return Err(wrong);
    }
    final attempt = _failures.begin('session ${base64.encode(current.idHash)}');
    if (attempt == null) {
      return Err(sessionEnded);
    }
    try {
      final account = await _repository.findById(current.details.accountId);
      final stored = account?.passwordHash;
      if (await _hashes.run(() => _hasher.verify(password, stored))) {
        attempt.succeed();
        return Ok(stored!);
      }
    } on Object catch (e) {
      attempt.cancel();
      if (e is ServerBusyException) {
        return Err(_busy);
      }
      rethrow;
    }
    if (attempt.hasLocked) {
      await _repository.endSession(current.idHash);
      return Err(sessionEnded);
    }
    return Err(wrong);
  }
}

/// The answer to a request without a session that still counts.
final sessionEnded = ApiError(code: .unauthorized, message: 'Please sign in.');

/// Why a new password in [field] was refused. The app shows its own text for
/// the name of the [problem].
ApiError refusedPassword(PasswordProblem problem, {required String field}) =>
    ApiError(
      code: .validationFailed,
      message: 'Pick another password.',
      fieldErrors: {field: problem.name},
    );

final _wrong = ApiError(
  code: .unauthorized,
  message: 'The email or the password is wrong.',
);
final _linkEnded = ApiError(
  code: .notFound,
  message: 'This link no longer works.',
);
final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many attempts. Try again in a few minutes.',
);
final _busy = ApiError(
  code: .serviceUnavailable,
  message: 'The server is busy. Try again in a moment.',
);

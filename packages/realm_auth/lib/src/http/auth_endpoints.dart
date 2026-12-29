import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart'
    show Headers, RelicApp, Request, SameSite, SetCookie;

import '../services/auth_service.dart';

/// Who may call an endpoint. Pass one to `handleAs`.
class SessionAuthenticator._(
  final AuthService _auth, {
  final bool _onlyAdmin = false,
  final bool _onlyConfirmed = false,
  final bool _inBackground = false,
}) implements Authenticator<CurrentSession> {
  /// Everyone who is signed in.
  SessionAuthenticator.anyone(AuthService auth) : this._(auth);

  /// Everyone who is signed in, for what the app asks by itself. It does not
  /// keep the session alive when nobody is there.
  SessionAuthenticator.inBackground(AuthService auth)
    : this._(auth, inBackground: true);

  /// Admins.
  SessionAuthenticator.admin(AuthService auth) : this._(auth, onlyAdmin: true);

  /// Admins who have confirmed their password a short while ago. Everything
  /// that manages accounts needs this.
  SessionAuthenticator.confirmedAdmin(AuthService auth)
    : this._(auth, onlyAdmin: true, onlyConfirmed: true);

  @override
  Future<ApiResult<CurrentSession>> authenticate(Request request) async {
    final token = _cookie(request, _sessionCookie);
    final current = token == null
        ? null
        : await _auth.resume(
            token,
            asAdmin: _onlyConfirmed,
            inBackground: _inBackground,
          );
    if (current == null) {
      return Err(sessionEnded);
    }
    if (_onlyAdmin && current.details.role != .admin) {
      return Err(
        ApiError(code: .forbidden, message: 'Only an admin can do this.'),
      );
    }
    if (_onlyConfirmed && !current.details.isElevated) {
      return Err(
        ApiError(code: .forbidden, message: 'Confirm your password first.'),
      );
    }
    return Ok(current);
  }
}

/// Registers signing in and out, and the routes for one's own account.
///
/// Set [trustProxy] as for `RateLimiter`.
void registerAuthEndpoints(
  RelicApp app,
  AuthService auth, {
  required bool trustProxy,
}) {
  // Only finds the address. A limit here would let one guest on the venue's
  // Wi-Fi use it up for the staff, so AuthService has the limits. The other
  // routes cost no more than looking up a cookie.
  final addresses = RateLimiter(maxRequests: 1, trustProxy: trustProxy);
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleSignIn(signIn, (request, body) async {
      final result = await auth.signIn(
        email: body.email,
        password: body.password,
        client: addresses.clientKey(request),
        deviceToken: deviceTokenOf(request),
      );
      return await replyWithSession(auth, request, result);
    })
    ..handleSignIn(signOut, (request, body) async {
      await _endSessions(auth, request);
      return Ok(
        Reply(
          body,
          headers: _setCookies([_setCookie(_sessionCookie, '', .zero)]),
        ),
      );
    })
    ..handleSignIn(completeSetup, (request, body) async {
      final result = await auth.completeSetup(
        token: body.token,
        email: body.email,
        password: body.password,
        deviceToken: deviceTokenOf(request),
      );
      return await replyWithSession(auth, request, result);
    })
    ..handleSignIn(acceptInvite, (request, body) async {
      final result = await auth.acceptInvite(
        token: body.token,
        password: body.password,
        deviceToken: deviceTokenOf(request),
      );
      return await replyWithSession(auth, request, result);
    })
    ..handleSignIn(resumeSession, (request, _) async {
      final current = await anyone.authenticate(request);
      return Ok(Reply(ResumedSessionDto(current.valueOrNull?.details)));
    })
    ..handleAs(getSession, anyone, (_, current, _) => Ok(current.details))
    ..handleAs(
      confirmPassword,
      SessionAuthenticator.admin(auth),
      (_, current, body) => auth.confirmPassword(current, body.password),
      maxBodyBytes: 4 * 1024,
    )
    ..handleAs(
      changePassword,
      anyone,
      (_, current, body) => auth.changePassword(
        current,
        currentPassword: body.currentPassword,
        newPassword: body.newPassword,
      ),
      maxBodyBytes: 4 * 1024,
    );
}

/// The answer to a [request] that signs in, for `handleSignIn`.
///
/// Gives the browser its cookies if [result] is a new session. The previous
/// person on a shared tablet is then done.
Future<ApiResult<Reply<SessionDto>>> replyWithSession(
  AuthService auth,
  Request request,
  ApiResult<NewSession> result,
) async {
  if (result.isOk) {
    await _endSessions(auth, request);
  }
  return result.map(
    (started) => Reply(
      started.session,
      headers: _setCookies([
        _setCookie(_sessionCookie, started.token, auth.sessionLength),
        _setCookie(
          _deviceCookie,
          started.deviceToken,
          AuthService.deviceMemory,
        ),
      ]),
    ),
  );
}

/// What an earlier sign-in gave the browser that sent [request], for
/// [AuthService.signIn] and [AuthService.enter].
String? deviceTokenOf(Request request) => _cookie(request, _deviceCookie);

const _sessionCookie = '__Secure-realm_session';

/// Signs nobody in. See `known_devices`.
const _deviceCookie = '__Secure-realm_device';

SetCookie _setCookie(String name, String value, Duration life) => SetCookie(
  name: name,
  value: value,
  maxAge: life.inSeconds,
  path: '/api/',
  secure: true,
  httpOnly: true,
  sameSite: SameSite.strict,
);

Headers _setCookies(List<SetCookie> cookies) => Headers.build(
  (headers) =>
      headers['set-cookie'] = [for (final cookie in cookies) cookie.encode()],
);

/// Ends the session in this browser. If a neighbouring site has planted a second
/// cookie, nobody can tell which one is real, so it ends both.
Future<void> _endSessions(AuthService auth, Request request) async {
  for (final token in _cookies(request, _sessionCookie).take(5)) {
    await auth.signOut(token);
  }
}

/// The only cookie called [name], or `null` if there are none or several.
String? _cookie(Request request, String name) {
  final values = _cookies(request, name);
  return values.length == 1 ? values.single : null;
}

List<String> _cookies(Request request, String name) => [
  for (final line in request.headers['cookie'] ?? const <String>[])
    for (final pair in line.split(';'))
      if (pair.trim().split('=') case [final key, final value]
          when key == name && value.isNotEmpty)
        value,
];

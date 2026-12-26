import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart'
    show Headers, RelicApp, Request, SameSite, SetCookie;

import 'player_registration_service.dart';

/// Registers `POST /api/v1/players/register` alongside `realm_auth` endpoints.
void registerPlayerAuthEndpoints(
  RelicApp app,
  PlayerRegistrationService registration,
  AuthService auth, {
  required bool trustProxy,
}) {
  final addresses = RateLimiter(maxRequests: 1, trustProxy: trustProxy);
  app.handleSignIn(registerPlayer, (request, body) async {
    final result = await registration.register(
      email: body.email,
      password: body.password,
      handle: body.handle,
      inviteCode: body.inviteCode,
      client: addresses.clientKey(request),
      deviceToken: _cookie(request, _deviceCookie),
    );
    if (result.isOk) {
      for (final token in _cookies(request, _sessionCookie).take(5)) {
        await auth.signOut(token);
      }
    }
    return result.map(
      (started) => Reply(
        started.session,
        headers: _setCookies([
          _setCookie(_sessionCookie, started.token, AuthService.sessionLength),
          _setCookie(
            _deviceCookie,
            started.deviceToken,
            AuthService.deviceMemory,
          ),
        ]),
      ),
    );
  });
}

const _sessionCookie = '__Secure-realm_session';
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

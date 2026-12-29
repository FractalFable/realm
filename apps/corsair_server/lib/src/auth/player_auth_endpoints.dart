import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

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
      deviceToken: deviceTokenOf(request),
    );
    return await replyWithSession(auth, request, result);
  });
}

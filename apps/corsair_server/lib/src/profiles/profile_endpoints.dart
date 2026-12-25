import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'profile_service.dart';

/// Registers `/api/v1/players/me` endpoints.
void registerProfileEndpoints(
  RelicApp app,
  ProfileService profiles,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(getMyProfile, anyone, (_, current, _) async {
      final profile = await profiles.getOrCreateProfile(
        accountId: current.details.accountId,
        email: current.details.email,
      );
      return Ok(profile);
    })
    ..handleAs(
      updateMyProfile,
      anyone,
      (_, current, body) => profiles.updateProfile(
        accountId: current.details.accountId,
        email: current.details.email,
        request: body,
      ),
    )
    ..handleAs(
      getLeaderboard,
      anyone,
      (_, _, body) async => Ok(await profiles.getLeaderboard(body)),
    );
}

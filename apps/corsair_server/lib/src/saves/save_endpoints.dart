import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'save_service.dart';

/// Registers `/api/v1/saves`, where each player sees only their own.
///
/// The app asks by itself, so none of it counts as the player being there.
void registerSaveEndpoints(RelicApp app, SaveService saves, AuthService auth) {
  final anyone = SessionAuthenticator.inBackground(auth);
  app
    ..handleAs(
      listSaves,
      anyone,
      (_, current, _) => saves.list(current.details.accountId),
    )
    ..handleAs(
      getSaves,
      anyone,
      (_, current, body) => saves.get(current.details.accountId, body),
    )
    ..handleAs(
      putSave,
      anyone,
      (_, current, body) => saves.put(current.details.accountId, body),
      // In JSON, a sign of the text takes up to six bytes.
      maxBodyBytes: 6 * maxSaveLength + 1024,
    );
}

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'arena_service.dart';

/// Registers `/api/v1/arena` endpoints.
void registerArenaEndpoints(
  RelicApp app,
  ArenaService arena,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      getOnlineArena,
      anyone,
      (_, current, _) async => Ok(await arena.get(current.details.accountId)),
    )
    ..handleAs(
      startOnlineArena,
      anyone,
      (_, current, _) => arena.start(current.details.accountId),
    )
    ..handleAs(
      takeArenaStep,
      anyone,
      (_, current, body) => arena.take(current.details.accountId, body),
    )
    ..handleAs(
      findArenaOpponent,
      anyone,
      (_, current, _) => arena.findOpponent(current.details.accountId),
    )
    ..handleAs(
      stopFindingArenaOpponent,
      anyone,
      (_, current, _) async => Ok(await arena.stop(current.details.accountId)),
    );
}

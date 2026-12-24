import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'matchmaking_service.dart';

/// Registers `/api/v1/matchmaking/*` endpoints.
void registerMatchmakingEndpoints(
  RelicApp app,
  MatchmakingService matchmaking,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      enqueueMatchmaking,
      anyone,
      (_, current, body) => matchmaking.enqueue(
        accountId: current.details.accountId,
        email: current.details.email,
        request: body,
      ),
    )
    ..handleAs(
      cancelMatchmaking,
      anyone,
      (_, current, _) async =>
          Ok(await matchmaking.cancel(current.details.accountId)),
    )
    ..handleAs(
      getMatchmakingStatus,
      anyone,
      (_, current, _) async =>
          Ok(await matchmaking.status(current.details.accountId)),
    );
}

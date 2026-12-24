import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'match_service.dart';

/// Registers `/api/v1/replays` endpoints.
void registerMatchEndpoints(
  RelicApp app,
  MatchService matches,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      listReplays,
      anyone,
      (_, current, _) async =>
          Ok(await matches.listReplays(current.details.accountId)),
    )
    ..handleAs(
      getReplay,
      anyone,
      (_, current, body) => matches.getReplay(
        requesterAccountId: current.details.accountId,
        matchId: body.matchId,
      ),
    );
}

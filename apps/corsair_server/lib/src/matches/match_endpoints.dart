import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import '../live/shared_match_hub.dart';
import 'match_service.dart';

/// Registers `/api/v1/matches/*` and `/api/v1/replays` endpoints.
void registerMatchEndpoints(
  RelicApp app,
  MatchService matches,
  AuthService auth, {
  SharedMatchHub? sharedMatches,
}) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(listLiveMatches, anyone, (_, current, _) async {
      final online = await matches.listLiveMatches();
      return Ok(
        LiveMatchListResponse(
          matches: [
            ...online.matches,
            ...?sharedMatches?.listFor(current.details.accountId),
          ],
        ),
      );
    })
    ..handleAs(
      getMyActiveMatch,
      anyone,
      (_, current, _) async =>
          Ok(await matches.getMyActiveMatch(current.details.accountId)),
    )
    ..handleAs(
      listMatchResults,
      anyone,
      (_, current, _) async =>
          Ok(await matches.listResults(current.details.accountId)),
    )
    ..handleAs(
      setCheckpoint,
      anyone,
      (_, current, body) => matches.setCheckpoint(
        accountId: current.details.accountId,
        matchId: body.matchId,
        sequence: body.sequence,
      ),
    )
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

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'tournament_service.dart';

/// Registers `/api/v1/tournaments` endpoints.
void registerTournamentEndpoints(
  RelicApp app,
  TournamentService tournaments,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      listTournaments,
      anyone,
      (_, current, _) async =>
          Ok(await tournaments.list(current.details.accountId)),
    )
    ..handleAs(
      createTournament,
      anyone,
      (_, current, body) => tournaments.create(
        accountId: current.details.accountId,
        email: current.details.email,
        request: body,
      ),
    )
    ..handleAs(
      getTournament,
      anyone,
      (_, current, body) => tournaments.get(current.details.accountId, body.id),
    )
    ..handleAs(
      actInTournament,
      anyone,
      (_, current, body) => tournaments.act(
        accountId: current.details.accountId,
        email: current.details.email,
        id: body.id,
        act: body.act,
      ),
    );
}

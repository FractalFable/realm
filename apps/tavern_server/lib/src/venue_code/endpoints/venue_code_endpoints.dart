import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/venue_code_service.dart';

/// Registers the routes for the code that guests need to order at a table.
/// Everyone who works here sees it and can change it, because whoever is on
/// shift writes it on the board. Guests cannot ask for it.
void registerVenueCodeEndpoints(
  RelicApp app,
  VenueCodeService codes,
  AuthService auth,
) {
  app
    ..handleAs(
      getVenueCode,
      // The staff app asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await codes.load()),
    )
    ..handleAs(
      renewVenueCode,
      SessionAuthenticator.anyone(auth),
      (_, current, _) async =>
          Ok(await codes.renew(by: current.details.accountId)),
    );
}

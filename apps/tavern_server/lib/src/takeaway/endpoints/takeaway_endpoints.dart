import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/takeaway_service.dart';

/// Registers the routes that say whether guests can order without a table, and
/// let everyone who works here pause that.
void registerTakeawayEndpoints(
  RelicApp app,
  TakeawayService takeaway,
  AuthService auth, {
  required RateLimiter reads,
}) {
  app
    ..handle(
      getTakeaway,
      (_, _) async => Ok(await takeaway.load()),
      limiter: reads,
    )
    ..handleAs(
      pauseTakeaway,
      SessionAuthenticator.anyone(auth),
      (_, _, body) async =>
          Ok(await takeaway.setPaused(isPaused: body.isPaused)),
    );
}

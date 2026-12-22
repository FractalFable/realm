import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/venue_repository.dart';

/// Registers the public venue routes. The branding is in the bootstrap route,
/// which `createRealmApp` adds.
void registerVenueEndpoints(
  RelicApp app,
  VenueRepository venue, {
  required RateLimiter limiter,
}) {
  app.handle(
    getOpeningHours,
    (_, _) async => Ok((await venue.load()).openingHours),
    limiter: limiter,
  );
}

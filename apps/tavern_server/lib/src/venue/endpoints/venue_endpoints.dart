import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/venue_repository.dart';
import '../services/opening_hours_service.dart';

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

/// Registers the routes with which admins change the opening hours.
void registerOpeningHoursEndpoints(
  RelicApp app,
  OpeningHoursService hours,
  AuthService auth,
) {
  final admin = SessionAuthenticator.admin(auth);
  Future<ApiResult<EmptyPayload>> done(Future<ApiResult<void>> change) async =>
      (await change).map((_) => const EmptyPayload());
  app
    ..handleAs(
      saveWeeklyHours,
      admin,
      (_, current, body) =>
          done(hours.saveWeek(body, by: current.details.accountId)),
    )
    ..handleAs(
      changeSpecialDays,
      admin,
      (_, current, body) =>
          done(hours.changeSpecialDays(body, by: current.details.accountId)),
      // Two months of days, each with a reason in every language.
      maxBodyBytes: 256 * 1024,
    );
}

import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/reservation_service.dart';

/// Registers the routes for reservations. Anybody can ask for a table, and sees
/// only their own. Everyone who works here sees them all and answers.
///
/// While the venue does not want new ones, as [takesNew] says at that moment,
/// only those that are there already go on: the guests may still come.
void registerReservationEndpoints(
  RelicApp app,
  ReservationService reservations,
  AuthService auth, {
  required bool Function() takesNew,
  required RateLimiter reads,
  required bool trustProxy,
}) {
  // There is no code that somebody would need first.
  final perGuest = RateLimiter(maxRequests: 5, trustProxy: trustProxy);
  final cancels = RateLimiter(maxRequests: 20, trustProxy: trustProxy);
  app
    ..handle(
      getReservationTimes,
      (_, _) async => takesNew()
          ? Ok(await reservations.times())
          : Err(reservationsTurnedOff),
      limiter: reads,
    )
    ..handle(
      requestReservation,
      (_, body) => reservations.request(body, takesNew: takesNew()),
      limiter: perGuest,
      maxBodyBytes: 4 * 1024,
    )
    ..handle(
      getMyReservations,
      (_, body) async => Ok(await reservations.mine(body)),
      limiter: reads,
      maxBodyBytes: 1024,
    )
    ..handle(
      cancelReservation,
      (_, body) => reservations.cancel(body),
      limiter: cancels,
      maxBodyBytes: 1024,
    )
    ..handleAs(
      getReservations,
      // The staff app asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await reservations.all()),
    )
    ..handleAs(
      answerReservation,
      SessionAuthenticator.anyone(auth),
      (_, _, body) async =>
          (await reservations.answer(body)).map((_) => const EmptyPayload()),
    );
}

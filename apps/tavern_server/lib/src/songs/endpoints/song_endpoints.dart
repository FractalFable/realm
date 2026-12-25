import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../guests/guest_limits.dart';
import '../../venue_code/services/venue_code_gate.dart';
import '../services/song_service.dart';

/// Registers the routes for songs. Guests at a table ask for them, with the
/// venue's code while there is a [venueCodeGate]. Everyone who works here sees them
/// all and decides about them.
void registerSongEndpoints(
  RelicApp app,
  SongService songs,
  AuthService auth, {
  required VenueCodeGate? Function() venueCodeGate,
  required RateLimiter reads,
  required bool trustProxy,
}) {
  // Guests on the venue's Wi-Fi share one address, so a single table has a
  // limit of its own. It also holds back someone with a photo of the code.
  final perAddress = RateLimiter(
    maxRequests: songsPerAddress,
    trustProxy: trustProxy,
  );
  final perTable = RateLimiter(maxRequests: 10);
  app
    ..handle(
      requestSong,
      (request, body) async {
        final gate = venueCodeGate();
        return perTable.allowKey(body.tableCode.value)
            ? (await songs.request(
                body,
                checkVenueCode: gate == null
                    ? null
                    : (now) => gate.check(
                        request,
                        body.tableCode,
                        given: body.venueCode,
                        now: now,
                      ),
              )).map((_) => const EmptyPayload())
            : Err(_tooMany);
      },
      limiter: perAddress,
      maxBodyBytes: 2 * 1024,
    )
    ..handle(
      getMySongs,
      (_, body) => songs.mine(body),
      limiter: reads,
      maxBodyBytes: 1024,
    )
    ..handleAs(
      getSongRequests,
      // The staff app asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await songs.all()),
    )
    ..handleAs(
      setSongStatus,
      SessionAuthenticator.anyone(auth),
      (_, _, body) async =>
          (await songs.setStatus(body)).map((_) => const EmptyPayload()),
    );
}

final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many song requests from this table. Try again in a minute.',
);

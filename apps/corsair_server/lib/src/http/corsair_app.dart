import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;

import '../arena/arena_endpoints.dart';
import '../arena/arena_service.dart';
import '../auth/player_auth_endpoints.dart';
import '../auth/player_registration_service.dart';
import '../card_lists/card_list_endpoints.dart';
import '../card_lists/card_list_service.dart';
import '../config/corsair_server_config.dart';
import '../decks/deck_endpoints.dart';
import '../decks/deck_service.dart';
import '../live/match_socket_hub.dart';
import '../live/online_players.dart';
import '../live/shared_match_hub.dart';
import '../matches/match_endpoints.dart';
import '../matches/match_service.dart';
import '../matchmaking/matchmaking_endpoints.dart';
import '../matchmaking/matchmaking_service.dart';
import '../profiles/profile_endpoints.dart';
import '../profiles/profile_service.dart';
import '../rooms/room_endpoints.dart';
import '../rooms/room_service.dart';
import '../saves/save_endpoints.dart';
import '../saves/save_service.dart';
import '../tournaments/tournament_endpoints.dart';
import '../tournaments/tournament_service.dart';

/// [endpoint] for a server that does not need to know who asks.
Endpoint<EmptyPayload, T> _ofAnyone<T>(Endpoint<EmptyPayload, T> endpoint) =>
    .get(
      endpoint.path,
      decodeRequest: endpoint.decodeRequest,
      encodeRequest: endpoint.encodeRequest,
      decodeResponse: endpoint.decodeResponse,
      encodeResponse: endpoint.encodeResponse,
      requiresAuth: false,
    );

/// Builds the Corsair [RelicApp] router serving health, bootstrap, public
/// config, auth, decks, rooms, matchmaking, replays, and live WebSockets.
RelicApp createCorsairServerApp({
  CorsairServerConfig config = const CorsairServerConfig(),
  String packVersion = starterPackVersion,
  CardPackManifest? cardPack,
  AuthService? auth,
  PlayerRegistrationService? registration,
  ProfileService? profiles,
  DeckService? decks,
  CardListService? cardLists,
  SaveService? saves,
  RoomService? rooms,
  MatchmakingService? matchmaking,
  ArenaService? arena,
  TournamentService? tournaments,
  MatchService? matches,
  LiveHub? live,
  OnlinePlayers? onlinePlayers,
  MatchSocketHub? matchSockets,
  SharedMatchHub? sharedMatches,
  bool? trustProxy,
}) {
  final effectiveTrustProxy = trustProxy ?? config.trustProxy;
  RateLimiter reads() =>
      RateLimiter(maxRequests: 600, trustProxy: effectiveTrustProxy);

  return createRealmApp(
    RealmServerSpec(
      serviceName: 'corsair_server',
      bootstrapPayload: () => AppBootstrap(
        branding: config.branding,
        capabilities: AppCapabilities(
          enabledModules: const {
            'corsair',
            'decks',
            'rooms',
            'matchmaking',
            'replays',
          },
        ),
      ).toJson(),
      bootstrapLimiter: reads(),
    ),
    configureRoutes: (app) {
      app
        ..serveManifest(
          '/api/v1/manifest.json',
          () async => WebAppManifest(name: config.name, path: '/'),
          limiter: reads(),
        )
        ..handle(
          getCorsairConfig,
          (_, _) => Ok(config.toConfigDto(packVersion: packVersion)),
          limiter: reads(),
        );
      final CardCatalog(:fingerprint, botFingerprint: botVersion) =
          buildDefaultCorsairCatalog(customPack: cardPack);
      final cardPackResponse = CardPackResponse(
        pack: cardPack,
        catalogFingerprint: fingerprint,
        botVersion: botVersion,
      );
      final cardVersionResponse = CardVersionResponse(
        catalogFingerprint: fingerprint,
        botVersion: botVersion,
      );
      // The cards of the owner are only for players. Without a pack there is
      // nothing to hide, and without a database there are no players.
      if (cardPack != null && auth != null) {
        app
          ..handleAs(
            getCardPack,
            SessionAuthenticator.inBackground(auth),
            (_, _, _) => Ok(cardPackResponse),
            limiter: reads(),
            keepsAnswer: true,
          )
          ..handleAs(
            getCardVersion,
            SessionAuthenticator.inBackground(auth),
            (_, _, _) => Ok(cardVersionResponse),
            limiter: reads(),
          );
      } else {
        app
          ..handle(
            _ofAnyone(getCardPack),
            (_, _) => Ok(cardPackResponse),
            limiter: reads(),
            keepsAnswer: true,
          )
          ..handle(
            _ofAnyone(getCardVersion),
            (_, _) => Ok(cardVersionResponse),
            limiter: reads(),
          );
      }

      if (auth != null) {
        // Without a limiter, because it is asked for every picture.
        app.handleAs(
          checkBrandingAccess,
          SessionAuthenticator.inBackground(auth),
          (_, _, _) => const Ok(EmptyPayload()),
        );
        registerAuthEndpoints(app, auth, trustProxy: effectiveTrustProxy);
        if (registration != null) {
          registerPlayerAuthEndpoints(
            app,
            registration,
            auth,
            trustProxy: effectiveTrustProxy,
          );
        }
        if (profiles != null) {
          registerProfileEndpoints(app, profiles, auth);
        }
        if (decks != null) {
          registerDeckEndpoints(app, decks, auth);
        }
        if (cardLists != null) {
          registerCardListEndpoints(app, cardLists, auth);
        }
        if (saves != null) {
          registerSaveEndpoints(app, saves, auth);
        }
        if (rooms != null) {
          registerRoomEndpoints(app, rooms, auth);
        }
        if (matchmaking != null) {
          registerMatchmakingEndpoints(app, matchmaking, auth);
        }
        if (arena != null) {
          registerArenaEndpoints(app, arena, auth);
        }
        if (tournaments != null) {
          registerTournamentEndpoints(app, tournaments, auth);
        }
        if (matches != null) {
          registerMatchEndpoints(
            app,
            matches,
            auth,
            sharedMatches: sharedMatches,
          );
        }
        if (live != null) {
          app.serveLive<CurrentSession>(
            '/api/v1/ws',
            live,
            SessionAuthenticator.inBackground(auth),
            onScreen: onlinePlayers == null
                ? null
                : (session) => onlinePlayers.add(
                    session.details.accountId,
                    () => auth.isStillOpen(session),
                  ),
          );
          onlinePlayers?.register(app, auth);
        }
        matchSockets?.register(app, auth);
        sharedMatches?.register(app, auth);
      } else {
        app.handleSignIn(
          resumeSession,
          (_, _) => const Ok(Reply(ResumedSessionDto(null))),
        );
      }
    },
  );
}

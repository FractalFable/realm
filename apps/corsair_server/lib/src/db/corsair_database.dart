import 'dart:async';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';

import '../arena/arena_repository.dart';
import '../arena/arena_service.dart';
import '../auth/password_reset_service.dart';
import '../auth/player_access_service.dart';
import '../auth/player_invite_repository.dart';
import '../auth/player_registration_service.dart';
import '../card_lists/card_list_repository.dart';
import '../card_lists/card_list_service.dart';
import '../config/corsair_server_config.dart';
import '../decks/deck_repository.dart';
import '../decks/deck_service.dart';
import '../live/coach_desk.dart';
import '../live/match_socket_hub.dart';
import '../live/online_players.dart';
import '../live/shared_match_hub.dart';
import '../matches/match_repository.dart';
import '../matches/match_service.dart';
import '../matchmaking/matchmaking_repository.dart';
import '../matchmaking/matchmaking_service.dart';
import '../profiles/profile_repository.dart';
import '../profiles/profile_service.dart';
import '../rooms/room_repository.dart';
import '../rooms/room_service.dart';
import '../saves/save_repository.dart';
import '../saves/save_service.dart';
import '../tournaments/tournament_repository.dart';
import '../tournaments/tournament_service.dart';

/// Corsair's Postgres database, migrations, and wired application services.
final class CorsairDatabase._(
  final Pool<void> _pool,
  final CorsairServerConfig _config,
  final CardCatalog _catalog,
  final String _packVersion,
  final Duration _disconnectGrace,
  final Duration _emoteCooldown,
  final int _maxInboundBytes,
  final int _maxMessagesPerWindow,
  final Duration _rateLimitWindow,
  final Duration _sessionCheck,
  final Duration _staleRoomTtl,
  final PasswordHasher _hasher,
  final DateTime Function() _clock,
) {
  /// Opens the database configured by `DATABASE_URL_FILE` or `DATABASE_URL` in
  /// [environment] and applies `realm_auth` + `corsair` migrations.
  ///
  /// Returns `null` if neither variable is set.
  static Future<CorsairDatabase?> open(
    Map<String, String> environment, {
    required Directory defaultMigrations,
    required Directory defaultAuthMigrations,
    CorsairServerConfig? config,
    CardCatalog? catalog,
    String packVersion = starterPackVersion,
    Duration disconnectGrace = const Duration(seconds: 90),
    Duration emoteCooldown = MatchEmote.cooldown,
    int maxInboundBytes = 16 * 1024,
    int maxMessagesPerWindow = 60,
    Duration rateLimitWindow = const Duration(seconds: 5),
    Duration sessionCheck = const Duration(seconds: 30),
    Duration staleRoomTtl = const Duration(minutes: 30),
    PasswordHasher hasher = const PasswordHasher(),
    DateTime Function() clock = DateTime.now,
  }) async {
    final resolvedConfig =
        config ?? CorsairServerConfig.fromEnvironment(environment);
    final url = resolvedConfig.databaseUrl;
    if (url == null) {
      return null;
    }

    final settings = ServerSettings(environment);

    final migrations = [
      authMigrations(
        settings.readFolder(
          'AUTH_MIGRATIONS_DIR',
          ifUnset: defaultAuthMigrations,
        ),
      ),
      MigrationSource.fromDirectory(
        'corsair',
        settings.readFolder('MIGRATIONS_DIR', ifUnset: defaultMigrations),
      ),
    ];

    final pool = await openMigratedDatabase(url, migrations);

    return CorsairDatabase._(
      pool,
      resolvedConfig,
      catalog ?? buildDefaultCorsairCatalog(),
      packVersion,
      disconnectGrace,
      emoteCooldown,
      maxInboundBytes,
      maxMessagesPerWindow,
      rateLimitWindow,
      sessionCheck,
      staleRoomTtl,
      hasher,
      clock,
    );
  }

  /// Runtime configuration used to wire this database.
  CorsairServerConfig get config => _config;

  /// Active card catalog for deck validation and rules enforcement.
  CardCatalog get catalog => _catalog;

  late final HashQueue _hashes = HashQueue();

  /// How long players stay signed in, used or not: as long as the server
  /// remembers a browser. A game does not need the short limits of staff, whose
  /// tablet lies on a bar.
  static const sessionLength = AuthService.deviceMemory;

  late final AuthRepository _authRepository = AuthRepository(
    _pool,
    idleLimit: sessionLength,
  );

  /// Signs players and admins in and out.
  late final AuthService auth = AuthService(
    _authRepository,
    OneTimeTokenRepository(_pool),
    hasher: _hasher,
    hashes: _hashes,
    clock: _clock,
    sessionLength: sessionLength,
  );

  /// Invites for new players while registration is invite-only.
  late final PlayerInviteRepository invites = PlayerInviteRepository(
    _pool,
    clock: _clock,
  );

  /// Registers new players, with an invite where one is needed.
  late final PlayerRegistrationService registration = PlayerRegistrationService(
    _pool,
    auth,
    invites,
    registrationMode: _config.registrationMode,
    hasher: _hasher,
    hashes: _hashes,
    clock: _clock,
  );

  /// Who may play here.
  late final PlayerAccessService access = PlayerAccessService(
    _pool,
    AccountService(_pool, clock: _clock),
  );

  /// Links for players who forgot their password.
  late final PasswordResetService passwordResets = PasswordResetService(
    _pool,
    AccountService(_pool, clock: _clock),
  );

  /// Player profiles and Elo ratings.
  late final ProfileService profiles = ProfileService(ProfileRepository(_pool));

  /// Cloud-saved decks with server-side constructed legality validation.
  late final DeckService decks = DeckService(
    DeckRepository(_pool),
    _catalog,
    clock: _clock,
  );

  /// The cards that players own, want, and plan to buy.
  late final CardListService cardLists = CardListService(
    CardListRepository(_pool),
  );

  /// What players have reached, for all of their devices.
  late final SaveService saves = SaveService(SaveRepository(_pool));

  late final RoomRepository _roomRepository = RoomRepository(_pool);

  /// Every match with its actions.
  late final MatchRepository matchRepository = MatchRepository(_pool);

  /// Authoritative match state, persistence, and deterministic replays.
  late final MatchService matches = MatchService(
    matchRepository,
    profiles,
    _catalog,
    packVersion: _packVersion,
    clock: _clock,
    onMatchFinished: (matchId) async {
      await _roomRepository.markMatchFinished(matchId);
      live.publish(CorsairLiveEvents.roomsChanged);
      // Not awaited, because the match still waits for this.
      unawaited(tournaments.settleAll());
    },
    onRematchStarted: _publishLobby,
  );

  /// Public and private game rooms.
  late final RoomService rooms = RoomService(
    _roomRepository,
    decks,
    matches,
    profiles,
    staleRoomTtl: _staleRoomTtl,
    clock: _clock,
    onChanged: _publishLobby,
  );

  /// Casual and Ranked matchmaking queues.
  late final MatchmakingService matchmaking = MatchmakingService(
    MatchmakingRepository(_pool),
    decks,
    matches,
    profiles,
    clock: _clock,
    onUpdated: _publishLobby,
  );

  /// The arena, in which players meet who have won as often.
  late final ArenaService arena = ArenaService(
    ArenaRepository(_pool),
    matches,
    _catalog,
    clock: _clock,
    onMatchStarted: _publishLobby,
  );

  /// Tournaments, with sign-up, pairings, and a bracket.
  late final TournamentService tournaments = TournamentService(
    TournamentRepository(_pool),
    matches,
    decks,
    profiles,
    giveUp: (matchId, accountId) => matchSockets.giveUp(matchId, accountId),
    enforceTime: () => matchSockets.enforceTime(),
    clock: _clock,
    onChanged: () => live.publish(CorsairLiveEvents.tournamentsChanged),
    onMatchStarted: _publishLobby,
  );

  /// A match that starts closes rooms and queue tickets of both players,
  /// wherever they found each other, so both lists can have changed.
  void _publishLobby() {
    live
      ..publish(CorsairLiveEvents.roomsChanged)
      ..publish(CorsairLiveEvents.matchmakingUpdated);
  }

  /// Live lobby/matchmaking hint hub (`/api/v1/ws`).
  late final LiveHub live = LiveHub(clock: _clock);

  /// Who has the app open.
  late final OnlinePlayers onlinePlayers = OnlinePlayers(
    findHandles: profiles.findHandles,
    findOpponents: matchRepository.findActiveOpponents,
    onChanged: () => live.publish(CorsairLiveEvents.playersChanged),
    sessionCheck: _sessionCheck,
  );

  late final CoachDesk _coach = CoachDesk(_catalog);

  /// Per-match authoritative WebSocket hub (`/api/v1/matches/:matchId/ws`).
  late final MatchSocketHub matchSockets = MatchSocketHub(
    matches,
    coach: _coach,
    disconnectGrace: _disconnectGrace,
    turnLimit: _config.turnLimit,
    emoteCooldown: _emoteCooldown,
    maxInboundBytes: _maxInboundBytes,
    maxMessagesPerWindow: _maxMessagesPerWindow,
    rateLimitWindow: _rateLimitWindow,
    sessionCheck: _sessionCheck,
    clock: _clock,
  );

  /// Matches that run on the devices of players, for others to watch.
  late final SharedMatchHub sharedMatches = SharedMatchHub(
    findHandles: profiles.findHandles,
    onChanged: () => live.publish(CorsairLiveEvents.roomsChanged),
    sessionCheck: _sessionCheck,
    clock: _clock,
  );

  /// Ends what the current cards cannot continue, and returns how many matches
  /// that were.
  ///
  /// Call it once, before players connect: the owner may have changed the card
  /// pack since the last start.
  Future<int> adaptToCards() async {
    await matchmaking.dropIllegalDecks();
    await rooms.closeIllegalDecks();
    return await matches.closeUnplayableMatches();
  }

  /// Closes active match sockets, timers, and the Postgres connection pool.
  Future<void> close() async {
    await tournaments.close();
    await matchSockets.close();
    await sharedMatches.close();
    onlinePlayers.close();
    _coach.close();
    await _pool.close();
  }
}

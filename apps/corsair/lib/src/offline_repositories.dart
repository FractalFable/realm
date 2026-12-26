import 'dart:async';

import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/foundation.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Default neutral white-label branding used when no runtime branding override
/// is supplied.
AppBranding defaultCorsairBranding() =>
    AppBranding(name: 'Corsair', primaryColorArgb: 0xFF1D4ED8);

/// Tracks whether a player is currently signed in so offline-fallback
/// repositories avoid unauthenticated requests and open live sockets only when
/// a session is active.
final class CorsairSessionStatus extends ChangeNotifier {
  bool _isSignedIn = false;

  /// Whether a player session is currently active.
  bool get isSignedIn => _isSignedIn;

  /// Updates [isSignedIn] and notifies listeners if the value changed.
  set isSignedIn(bool value) {
    if (_isSignedIn == value) {
      return;
    }
    _isSignedIn = value;
    notifyListeners();
  }
}

/// Injectable runtime dependencies for `CorsairApp`.
///
/// Production startup creates live HTTP/WebSocket dependencies with automatic
/// offline fallback via [CorsairDependencies.live]; tests and standalone
/// offline sessions can inject fakes directly or call
/// [CorsairDependencies.offline].
final class CorsairDependencies {
  /// Creates a [CorsairDependencies] container.
  const CorsairDependencies({
    required this.catalogRepository,
    required this.deckRepository,
    required this.authRepository,
    required this.lobbyRepository,
    this.initialCatalog,
    this.matchRepository,
    this.branding,
    this.sessionStatus,
    this.onDispose,
  });

  /// Creates an offline-ready dependency bundle backed by built-in starter
  /// packs, local starter decks, and in-memory fakes.
  factory CorsairDependencies.offline({
    CatalogRepository? catalogRepository,
    DeckRepository? deckRepository,
    PlayerAuthRepository? authRepository,
    LobbyRepository? lobbyRepository,
    MatchSessionRepository? matchRepository,
    AppBranding? branding,
  }) {
    final defaultCatalog = buildDefaultCorsairCatalog();
    final fakeLobby = lobbyRepository ?? FakeLobbyRepository.preview();
    final fakeMatch = matchRepository ?? FakeMatchSessionRepository();
    return CorsairDependencies(
      catalogRepository:
          catalogRepository ??
          FakeCatalogRepository(
            initialCatalog: defaultCatalog,
            starterCatalog: defaultCatalog,
          ),
      deckRepository:
          deckRepository ?? LocalDeckRepository(catalog: defaultCatalog),
      authRepository: authRepository ?? FakePlayerAuthRepository(),
      lobbyRepository: fakeLobby,
      matchRepository: fakeMatch,
      branding: branding,
      onDispose: () {
        if (lobbyRepository == null && fakeLobby is FakeLobbyRepository) {
          unawaited(fakeLobby.dispose());
        }
        if (matchRepository == null &&
            fakeMatch is FakeMatchSessionRepository) {
          unawaited(fakeMatch.dispose());
        }
      },
    );
  }

  /// Creates live backend repositories targeting [config] with automatic
  /// offline fallback to local starter decks and solo play when signed out or
  /// when the backend is unreachable.
  ///
  /// Closes [api] at the end. [catalog] comes from [loadServerCatalog].
  factory CorsairDependencies.live(
    ClientEndpointConfig config, {
    required ApiClient api,
    required CardCatalog catalog,
    AppBranding? branding,
  }) {
    final live = LiveConnection(config: config, path: lobbyLiveUpdatesPath);
    final matchRepository = WebSocketMatchRepository(config);
    final sessionStatus = CorsairSessionStatus();
    final localDecks = LocalDeckRepository(catalog: catalog);
    final lobbyRepository = OfflineFallbackLobbyRepository(
      remote: ApiLobbyRepository(api: api, live: live),
      sessionStatus: sessionStatus,
    );

    return CorsairDependencies(
      initialCatalog: catalog,
      catalogRepository: FakeCatalogRepository(
        initialCatalog: catalog,
        starterCatalog: catalog,
      ),
      deckRepository: OfflineFallbackDeckRepository(
        remote: ApiDeckRepository(api),
        local: localDecks,
        sessionStatus: sessionStatus,
      ),
      authRepository: OfflineFallbackAuthRepository(
        remote: ApiPlayerAuthRepository(api),
      ),
      lobbyRepository: lobbyRepository,
      matchRepository: matchRepository,
      branding: branding,
      sessionStatus: sessionStatus,
      onDispose: () {
        unawaited(lobbyRepository.dispose());
        unawaited(matchRepository.dispose());
        sessionStatus.dispose();
        api.close();
      },
    );
  }

  /// The cards to start with, or `null` for the built-in ones.
  final CardCatalog? initialCatalog;

  /// Source of the active card catalog and runtime JSON pack imports.
  final CatalogRepository catalogRepository;

  /// Persistence gateway for saved decks (with offline starter fallback).
  final DeckRepository deckRepository;

  /// Authentication and player profile gateway.
  final PlayerAuthRepository authRepository;

  /// Multiplayer rooms, matchmaking, replays, and live signal gateway.
  final LobbyRepository lobbyRepository;

  /// Optional WebSocket transport for authoritative online matches.
  final MatchSessionRepository? matchRepository;

  /// Optional white-label branding override (defaults to neutral Corsair).
  final AppBranding? branding;

  /// Optional session tracker synchronized with `PlayerAuthCubit`.
  final CorsairSessionStatus? sessionStatus;

  /// Optional cleanup hook invoked when `CorsairApp` is disposed.
  final VoidCallback? onDispose;
}

/// The built-in cards, and those that whoever runs the server has added.
///
/// Without an answer it returns only the built-in ones, which is enough for solo
/// play. Load it before the app starts: a table that is open cannot change
/// cards.
Future<CardCatalog> loadServerCatalog(ApiClient api) async {
  final result = await api.call(getCardPack, const EmptyPayload());
  return buildDefaultCorsairCatalog(customPack: result.valueOrNull?.pack);
}

/// The name and color that whoever runs the server has chosen, or `null` if it
/// does not answer.
Future<AppBranding?> loadServerBranding(ApiClient api) async =>
    (await api.call(_bootstrap, const EmptyPayload())).valueOrNull?.branding;

final _bootstrap = Endpoint<EmptyPayload, AppBootstrap>.get(
  '/api/v1/bootstrap',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: (value) => value.toJson(),
  decodeResponse: AppBootstrap.fromJson,
  encodeResponse: (value) => value.toJson(),
  requiresAuth: false,
);

bool _isBackendUnavailable(ApiError error) => switch (error.code) {
  .networkError || .serviceUnavailable || .notFound || .internalError => true,
  .badRequest ||
  .unauthorized ||
  .forbidden ||
  .conflict ||
  .rateLimited ||
  .validationFailed => false,
};

/// Wraps a remote [PlayerAuthRepository] so initial bootstrap degrades
/// gracefully to offline signed-out mode when no backend is reachable.
final class const OfflineFallbackAuthRepository({
  required final PlayerAuthRepository remote,
}) implements PlayerAuthRepository {
  @override
  Future<ApiResult<CorsairConfigDto>> loadConfig() async {
    final result = await remote.loadConfig();
    return switch (result) {
      Ok() => result,
      Err(:final error) when _isBackendUnavailable(error) => const Ok(
        CorsairConfigDto(registrationMode: .inviteOnly),
      ),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<SessionDto?>> resumeSession() async {
    final result = await remote.resumeSession();
    return switch (result) {
      Ok() => result,
      Err(:final error) when _isBackendUnavailable(error) => const Ok(null),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<SessionDto>> signIn({
    required String email,
    required String password,
  }) => remote.signIn(email: email, password: password);

  @override
  Future<ApiResult<SessionDto>> register({
    required String email,
    required String password,
    required String handle,
    String? inviteCode,
  }) => remote.register(
    email: email,
    password: password,
    handle: handle,
    inviteCode: inviteCode,
  );

  @override
  Future<ApiResult<EmptyPayload>> signOut() => remote.signOut();

  @override
  Future<ApiResult<PlayerProfileDto>> loadProfile() => remote.loadProfile();

  @override
  Future<ApiResult<PlayerProfileDto>> updateProfile(
    UpdateProfileRequest request,
  ) => remote.updateProfile(request);
}

/// Wraps a remote [DeckRepository] with [LocalDeckRepository] fallback when
/// signed out or when the backend cannot be reached.
final class const OfflineFallbackDeckRepository({
  required final DeckRepository remote,
  required final LocalDeckRepository local,
  required final CorsairSessionStatus sessionStatus,
}) implements DeckRepository {
  @override
  Future<ApiResult<List<SavedDeckDto>>> listDecks() async {
    if (!sessionStatus.isSignedIn) {
      return await local.listDecks();
    }
    final result = await remote.listDecks();
    return switch (result) {
      Ok() => result,
      Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized =>
        await local.listDecks(),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request) async {
    if (!sessionStatus.isSignedIn) {
      return await local.saveDeck(request);
    }
    return await remote.saveDeck(request);
  }

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) async {
    if (!sessionStatus.isSignedIn) {
      return await local.deleteDeck(id);
    }
    return await remote.deleteDeck(id);
  }
}

/// Wraps a remote [LobbyRepository] so signed-out and offline clients render an
/// empty, error-free lobby and only open live WebSockets while signed in.
final class OfflineFallbackLobbyRepository({
  required final LobbyRepository remote,
  required final CorsairSessionStatus sessionStatus,
}) implements LobbyRepository {
  this {
    sessionStatus.addListener(_syncLiveSubscription);
  }

  static final ApiError _signInRequired = ApiError(
    code: .unauthorized,
    message: 'Sign in from the Account tab to play online multiplayer.',
  );

  final StreamController<LiveSignal> _signals =
      StreamController<LiveSignal>.broadcast();

  StreamSubscription<LiveSignal>? _remoteSubscription;
  bool _disposed = false;

  void _syncLiveSubscription() {
    if (_disposed) {
      return;
    }
    if (sessionStatus.isSignedIn) {
      _remoteSubscription ??= remote.liveSignals().listen(
        (signal) {
          if (!_signals.isClosed) {
            _signals.add(signal);
          }
        },
        onError: (_) {
          // LiveConnection handles reconnection and surfaces LiveLost.
        },
      );
    } else {
      unawaited(_remoteSubscription?.cancel());
      _remoteSubscription = null;
    }
  }

  /// Releases the underlying live socket subscription and stream controller.
  Future<void> dispose() async {
    _disposed = true;
    sessionStatus.removeListener(_syncLiveSubscription);
    await _remoteSubscription?.cancel();
    _remoteSubscription = null;
    if (!_signals.isClosed) {
      await _signals.close();
    }
  }

  @override
  Future<ApiResult<List<RoomSummaryDto>>> listRooms() async {
    if (!sessionStatus.isSignedIn) {
      return const Ok(<RoomSummaryDto>[]);
    }
    final result = await remote.listRooms();
    return switch (result) {
      Ok() => result,
      Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized =>
        const Ok(<RoomSummaryDto>[]),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<RoomSummaryDto>> createRoom(CreateRoomRequest request) {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.createRoom(request);
  }

  @override
  Future<ApiResult<RoomSummaryDto>> joinRoom(JoinRoomRequest request) {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.joinRoom(request);
  }

  @override
  Future<ApiResult<EmptyPayload>> leaveRoom(String roomId) {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.leaveRoom(roomId);
  }

  @override
  Future<ApiResult<MatchmakingStatusDto>> enqueue(
    EnqueueMatchmakingRequest request,
  ) {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.enqueue(request);
  }

  @override
  Future<ApiResult<MatchmakingStatusDto>> cancelQueue() {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.cancelQueue();
  }

  @override
  Future<ApiResult<MatchmakingStatusDto>> getQueueStatus() async {
    if (!sessionStatus.isSignedIn) {
      return const Ok(MatchmakingStatusDto(inQueue: false));
    }
    final result = await remote.getQueueStatus();
    return switch (result) {
      Ok() => result,
      Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized =>
        const Ok(MatchmakingStatusDto(inQueue: false)),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<List<ReplaySummaryDto>>> listReplays() async {
    if (!sessionStatus.isSignedIn) {
      return const Ok(<ReplaySummaryDto>[]);
    }
    final result = await remote.listReplays();
    return switch (result) {
      Ok() => result,
      Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized =>
        const Ok(<ReplaySummaryDto>[]),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<MatchReplayResponse>> getReplay(String matchId) {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.getReplay(matchId);
  }

  @override
  Future<ApiResult<LeaderboardResponse>> getLeaderboard({
    QueueMode mode = .ranked,
    int limit = 25,
  }) async {
    final empty = LeaderboardResponse(mode: mode, entries: const []);
    if (!sessionStatus.isSignedIn) {
      return Ok(empty);
    }
    final result = await remote.getLeaderboard(mode: mode, limit: limit);
    return switch (result) {
      Ok() => result,
      Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized =>
        Ok(empty),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<List<LiveMatchSummaryDto>>> listLiveMatches() async {
    if (!sessionStatus.isSignedIn) {
      return const Ok(<LiveMatchSummaryDto>[]);
    }
    final result = await remote.listLiveMatches();
    return switch (result) {
      Ok() => result,
      Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized =>
        const Ok(<LiveMatchSummaryDto>[]),
      Err() => result,
    };
  }

  @override
  Future<ApiResult<ActiveMatchSummaryDto?>> getMyActiveMatch() async {
    if (!sessionStatus.isSignedIn) {
      return const Ok(null);
    }
    final result = await remote.getMyActiveMatch();
    return switch (result) {
      Ok() => result,
      Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized =>
        const Ok(null),
      Err() => result,
    };
  }

  @override
  Stream<LiveSignal> liveSignals() {
    _syncLiveSubscription();
    return _signals.stream;
  }
}

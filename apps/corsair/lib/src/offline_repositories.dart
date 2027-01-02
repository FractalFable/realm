import 'dart:async';
import 'dart:convert';

import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_results/corsair_results.dart';
import 'package:corsair_review/corsair_review.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter/foundation.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'mode_match.dart';
import 'tournament_pages.dart';

/// Default neutral white-label branding used when no runtime branding override
/// is supplied.
AppBranding defaultCorsairBranding() =>
    AppBranding(name: 'Corsair', primaryColorArgb: 0xFFE8261C);

/// Tracks whether a player is currently signed in so offline-fallback
/// repositories avoid unauthenticated requests and open live sockets only when
/// a session is active.
final class CorsairSessionStatus extends ChangeNotifier {
  String? _accountId;

  /// Whether a player session is currently active.
  bool get isSignedIn => _accountId != null;

  /// The account of the active session, or `null` when signed out.
  String? get accountId => _accountId;

  /// Whether the server could not be reached when the app last looked for it.
  bool isServerGone = false;

  /// Keeps what the account does not have when somebody signs out, or when
  /// another player signs in.
  AccountSync? sync;

  /// Updates [accountId] and notifies listeners if the value changed.
  set accountId(String? value) {
    if (_accountId == value) {
      return;
    }
    _accountId = value;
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
    required this.cardListRepository,
    this.initialCatalog,
    this.matchRepository,
    this.matchReplays,
    this.sharedMatches,
    this.matchPictures,
    this.localMatches,
    this.matchLogs,
    this.replayFlags,
    this.openBot,
    this.openPairs,
    this.resultRepository,
    this.onlineArenaRepository,
    this.tournamentRepository,
    this.storage,
    this.cardPictures,
    this.cardPrints,
    this.branding,
    this.sessionStatus,
    this.saves,
    this.onDispose,
  });

  /// Creates an offline-ready dependency bundle backed by built-in starter
  /// packs or [catalog], local starter decks, and in-memory fakes.
  factory CorsairDependencies.offline({
    CardCatalog? catalog,
    CatalogRepository? catalogRepository,
    DeckRepository? deckRepository,
    PlayerAuthRepository? authRepository,
    LobbyRepository? lobbyRepository,
    CardListRepository? cardListRepository,
    ResultRepository? resultRepository,
    OnlineArenaRepository? onlineArenaRepository,
    TournamentRepository? tournamentRepository,
    MatchSessionRepository? matchRepository,
    MatchReplayRepository? matchReplays,
    SharedMatchRepository? sharedMatches,
    CorsairSessionStatus? sessionStatus,
    RemoteSaves? saves,
    LocalMatchStore? localMatches,
    MatchLogStore? matchLogs,
    ReplayFlagStore? replayFlags,
    PairPlayer Function(CardCatalog catalog)? openPairs,
    AppStorage? storage,
    AppBranding? branding,
  }) {
    final defaultCatalog = catalog ?? buildDefaultCorsairCatalog();
    final fakeLobby =
        lobbyRepository ?? FakeLobbyRepository.preview(catalog: defaultCatalog);
    final fakeMatch = matchRepository ?? FakeMatchSessionRepository();
    return CorsairDependencies(
      initialCatalog: catalog,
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
      cardListRepository: cardListRepository ?? FakeCardListRepository(),
      resultRepository: resultRepository,
      onlineArenaRepository: onlineArenaRepository,
      tournamentRepository: tournamentRepository,
      matchRepository: fakeMatch,
      matchReplays: matchReplays,
      sharedMatches: sharedMatches,
      openPairs: openPairs,
      sessionStatus: sessionStatus,
      saves: saves,
      localMatches: localMatches,
      matchLogs: matchLogs,
      replayFlags: replayFlags,
      storage: storage,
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
  /// Closes [api] at the end. The WebSockets come from [session]. Decks and
  /// the match that is going on stay in [storage].
  factory CorsairDependencies.live(
    ClientEndpointConfig config, {
    required ApiClient api,
    required ServerSession session,
    required ServerCards cards,
    required AppStorage storage,
    AppBranding? branding,
    VoidCallback? onSignedOut,
  }) {
    final watched = WatchedAppStorage(storage);
    final live = LiveConnection(
      config: config,
      path: lobbyLiveUpdatesPath,
      connect: session.connect,
    );
    final catalog = cards.catalog;
    final matchRepository = WebSocketMatchRepository(
      config,
      beforeConnect: cards.check,
      connectSocket: session.connect,
    );
    final sessionStatus = CorsairSessionStatus();
    final localDecks = LocalDeckRepository(catalog: catalog, storage: watched);
    final accountDecks = AccountDeckCopy(watched);
    final cardLists = SyncedCardListRepository(
      remote: ApiCardLists(api),
      storage: watched,
      accountId: () => sessionStatus.accountId,
    );
    final matchLogs = MatchLogStore(watched);
    final deckRepository = OfflineFallbackDeckRepository(
      remote: ApiDeckRepository(api),
      local: localDecks,
      accountDecks: accountDecks,
      storage: watched,
      sessionStatus: sessionStatus,
    );
    final lobbyRepository = OfflineFallbackLobbyRepository(
      remote: ApiLobbyRepository(api: api, live: live),
      sessionStatus: sessionStatus,
      onlineIdOf: deckRepository.onlineIdOf,
    );

    return CorsairDependencies(
      initialCatalog: catalog,
      catalogRepository: FakeCatalogRepository(
        initialCatalog: catalog,
        starterCatalog: catalog,
      ),
      deckRepository: deckRepository,
      authRepository: OfflineFallbackAuthRepository.keeping(
        watched,
        remote: ApiPlayerAuthRepository(api),
        accountDecks: accountDecks,
        sessionStatus: sessionStatus,
        cardLists: cardLists,
        onSignedOut: onSignedOut,
      ),
      lobbyRepository: lobbyRepository,
      cardListRepository: cardLists,
      resultRepository: ApiResultRepository(
        api,
        onDevice: matchLogs.results,
        isSignedIn: () => sessionStatus.isSignedIn,
        isServerGone: () => sessionStatus.isServerGone,
      ),
      onlineArenaRepository: ApiOnlineArenaRepository(
        api,
        isSignedIn: () => sessionStatus.isSignedIn,
        isServerGone: () => sessionStatus.isServerGone,
      ),
      tournamentRepository: ApiTournamentRepository(
        api,
        isSignedIn: () => sessionStatus.isSignedIn,
        isServerGone: () => sessionStatus.isServerGone,
        changes: () => tournamentChanges(lobbyRepository),
      ),
      matchRepository: matchRepository,
      matchReplays: ApiMatchReplayRepository(api),
      sharedMatches: ApiSharedMatchRepository(
        api,
        config,
        connect: session.connect,
        beforeWatching: cards.check,
      ),
      matchPictures: ApiMatchPictureRepository(api),
      localMatches: LocalMatchStore(watched),
      matchLogs: matchLogs,
      replayFlags: ReplayFlagStore(watched),
      openBot: openBotThinker,
      storage: watched,
      branding: branding,
      cardPictures: openCardPictureStore('corsair'),
      cardPrints: ServerCardPrints(api.getFile),
      sessionStatus: sessionStatus,
      saves: ApiRemoteSaves(api),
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

  /// The cards that the player owns, wants, and plans to buy.
  final CardListRepository cardListRepository;

  /// How the matches of the player ended, or `null` for only those that
  /// [matchLogs] knows.
  final ResultRepository? resultRepository;

  /// The runs in the arena against people, or `null` without a server.
  final OnlineArenaRepository? onlineArenaRepository;

  /// The tournaments between people, or `null` without a server.
  final TournamentRepository? tournamentRepository;

  /// Optional WebSocket transport for authoritative online matches.
  final MatchSessionRepository? matchRepository;

  /// The checkpoints and replays of online matches, or `null` without a server.
  final MatchReplayRepository? matchReplays;

  /// Lets others watch the matches on this device, and the player theirs, or
  /// `null` without a server. It needs a [sessionStatus].
  final SharedMatchRepository? sharedMatches;

  /// The own pictures of the players in online matches, or `null` without a
  /// server.
  final MatchPictureRepository? matchPictures;

  /// Where an unfinished solo match stays when the page closes, or `null` to
  /// forget it.
  final LocalMatchStore? localMatches;

  /// Where the private logs of the last solo matches stay for a report, or
  /// `null` to keep none.
  final MatchLogStore? matchLogs;

  /// Where the flags of replays stay, or `null` to forget them with the replay.
  final ReplayFlagStore? replayFlags;

  /// Opens another thread for the bot of matches on this device. Without it,
  /// the page stops while the bot thinks.
  final OpenBotThinker? openBot;

  /// Plays the games between bots in a tournament, or `null` to do so on other
  /// threads.
  final PairPlayer Function(CardCatalog catalog)? openPairs;

  /// Where the solo modes keep their progress and their unfinished matches, or
  /// `null` to forget both with the page.
  final AppStorage? storage;

  /// Where the player's own pictures for cards are, or `null` to forget them
  /// with the page.
  final CardPictureStore? cardPictures;

  /// How the cards look, to find them in a picture of a deck, or `null` to read
  /// only lists.
  final CardPrintRepository? cardPrints;

  /// Optional white-label branding override (defaults to neutral Corsair).
  final AppBranding? branding;

  /// Optional session tracker synchronized with `PlayerAuthCubit`.
  final CorsairSessionStatus? sessionStatus;

  /// What the account keeps for all devices of the player, or `null` without a
  /// server. It needs a [sessionStatus] and a [WatchedAppStorage] as [storage].
  final RemoteSaves? saves;

  /// Optional cleanup hook invoked when `CorsairApp` is disposed.
  final VoidCallback? onDispose;
}

/// The built-in cards and those that whoever runs the server has added, or only
/// the latter with their own rules.
final class ServerCards {
  /// Creates the [catalog] of a page that asks [_api] about it.
  ServerCards(
    this._api,
    this.catalog, {
    this.isOnlyForPlayers = false,
    this.isKnown = true,
    this.botVersion,
  });

  /// Throws if a card has the ID of a built-in one, which a new version of the
  /// app can have added.
  factory ServerCards._of(ApiClient api, CardPackResponse response) =>
      ServerCards(
        api,
        buildDefaultCorsairCatalog(customPack: response.pack),
        isOnlyForPlayers: response.pack != null,
        botVersion: response.botVersion,
      );

  /// Without an answer, those that the server had last time still count: decks
  /// and a match on this device can have them. Load them before the app starts:
  /// a table that is open cannot change cards.
  ///
  /// `null` if the server shows its cards only to players and nobody is signed
  /// in. Then those from last time do not count either.
  ///
  /// Throws if this version of the app cannot read them, and has none from last
  /// time.
  static Future<ServerCards?> load(ApiClient api, LongTexts texts) async {
    // At once, because it takes a moment to read those from last time.
    final version = api.call(getCardVersion, const EmptyPayload());
    final kept = await _readKept(api, texts);
    if (kept == null) {
      // The app rather opens than waits for minutes for a server that does not
      // even answer this.
      final error = (await version).errorOrNull;
      final answer = error == null || error.message == ApiClient.unreadable
          ? await _ask(api)
          : Err<CardPackResponse, ApiError>(error);
      switch (answer) {
        case Ok(:final value):
          final cards = ServerCards._of(api, value);
          unawaited(_keep(texts, value));
          return cards;
        case Err(:final error) when error.code == .unauthorized:
          return null;
        case Err(:final error) when error.message == ApiClient.unreadable:
          throw const FormatException(ApiClient.unreadable);
        case Err():
          return ServerCards(api, buildDefaultCorsairCatalog(), isKnown: false);
      }
    }
    var isRefused = false;
    // Also when they come too late for this start.
    final next = version.then((answer) {
      isRefused = answer.errorOrNull?.code == .unauthorized;
      return switch (answer.valueOrNull) {
        final version? => kept._getNew(texts, version),
        null => null,
      };
    });
    final (cards, _) =
        await next.timeout(_patience, onTimeout: () => null) ?? (kept, true);
    return isRefused ? null : cards;
  }

  /// Those from last time, or `null` if there are none that this version of the
  /// app can read.
  static Future<ServerCards?> _readKept(ApiClient api, LongTexts texts) async {
    final text = await texts.read(_name);
    if (text == null) {
      return null;
    }
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return ServerCards._of(api, CardPackResponse.fromJson(json));
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// With a big bot, they can be a hundred megabytes, also on a slow line.
  static Future<ApiResult<CardPackResponse>> _ask(ApiClient api) => api.call(
    getCardPack,
    const EmptyPayload(),
    timeout: const Duration(minutes: 10),
  );

  /// Returns whether the device had room for it.
  static Future<bool> _keep(LongTexts texts, CardPackResponse response) async {
    final isKept = await texts.write(_name, jsonEncode(response.toJson()));
    if (!isKept) {
      await texts.remove(_name); // Better none than an old one.
    }
    return isKept;
  }

  /// Takes the cards of the server off this device. Newer ones that are still on
  /// their way do not stay either.
  Future<void> forget(LongTexts texts) {
    _isForgotten = true;
    return texts.remove(_name);
  }

  bool _isForgotten = false;

  static const _name = 'card_pack';

  final ApiClient _api;

  /// Whether [catalog] has cards that nobody should see who is not signed in.
  final bool isOnlyForPlayers;

  /// Whether the server has said, now or last time, which cards it has. If not,
  /// [catalog] has only the built-in ones.
  final bool isKnown;

  /// All cards.
  final CardCatalog catalog;

  /// Which bot came with them. See [CardPackResponse.botVersion].
  final String? botVersion;

  bool _isChecked = false;

  /// What the server had when [_getNew] was last asked, and what came of it.
  ((String, String?), Future<(ServerCards, bool)?>)? _last;

  /// Whether the server has other cards or another bot than these, which are
  /// then in [texts] for the next start. `false` if it does not say.
  Future<bool> getChanges(LongTexts texts) async {
    final version = (await _api.call(
      getCardVersion,
      const EmptyPayload(),
    )).valueOrNull;
    if (version == null) return false;
    final (_, isKept) = await _getNew(texts, version) ?? (this, false);
    return isKept;
  }

  /// The cards of the server if [version] is not that of these, and whether
  /// [texts] had room for them. `null` if they do not come, or if this version
  /// of the app cannot read them. It gets them only once.
  Future<(ServerCards, bool)?> _getNew(
    LongTexts texts,
    CardVersionResponse version,
  ) {
    final now = (version.catalogFingerprint, version.botVersion);
    if (now == (catalog.fingerprint, botVersion)) return Future.value();
    if (_last case (final last, final cards) when last == now) return cards;
    final cards = _fetchNew(texts);
    _last = (now, cards);
    return cards;
  }

  Future<(ServerCards, bool)?> _fetchNew(LongTexts texts) async {
    final answer = await _ask(_api);
    final response = answer.valueOrNull;
    if (response == null) {
      if (answer.errorOrNull?.message != ApiClient.unreadable) {
        _last = null; // The next time it may come.
      }
      return null;
    }
    final ServerCards next;
    try {
      next = ServerCards._of(_api, response);
      // Only a newer version can read them, whatever is wrong.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
    // A server of another version can count the same cards differently.
    return _isForgotten ||
            next.catalog.fingerprint == catalog.fingerprint &&
                next.botVersion == botVersion
        ? null
        : (next, await _keep(texts, response));
  }

  /// Throws unless the server plays with the same cards as [catalog]. Both the
  /// page with the built-in cards and the pack can be from last time, and then
  /// the table would show what a card did before.
  Future<void> check() async {
    if (_isChecked) {
      return;
    }
    final answer = await _api.call(getCardVersion, const EmptyPayload());
    switch (answer) {
      case Err(:final error) when error.code == .unauthorized:
        throw const CardsNotCheckedException('Sign in again to play.');
      case Err():
        throw const CardsNotCheckedException(
          'The server did not answer. Try again.',
        );
      case Ok(:final value)
          when value.catalogFingerprint != catalog.fingerprint:
        throw const CardsNotCheckedException(
          'The server has other cards now. Open the app again to play with them.',
        );
      case Ok():
        _isChecked = true;
    }
  }
}

/// Why an online match cannot open with the cards from last time.
final class const CardsNotCheckedException(final String message)
    implements Exception {
  @override
  String toString() => message;
}

/// The name and color that whoever runs the server has chosen, now or, without
/// an answer, last time. `null` if it never answered.
Future<AppBranding?> loadServerBranding(ApiClient api, AppStorage storage) =>
    _loadKept(
      api.call(_bootstrap, const EmptyPayload()),
      storage,
      name: 'bootstrap',
      encode: (bootstrap) => bootstrap.toJson(),
      use: (json) => json == null ? null : AppBootstrap.fromJson(json).branding,
    );

/// How long the app waits for a slow server when it could start without.
const _patience = Duration(seconds: 4);

/// What [use] makes of [answer], or of the last one that [storage] has under
/// [name], or of `null`.
Future<T> _loadKept<R, T>(
  Future<ApiResult<R>> answer,
  AppStorage storage, {
  required String name,
  required Map<String, Object?> Function(R value) encode,
  required T Function(Map<String, Object?>? json) use,
}) async {
  // Also when it comes too late for this start.
  final fresh = answer.then((result) {
    final value = result.valueOrNull;
    if (value == null) {
      return null;
    }
    final json = encode(value);
    if (!storage.write(name, jsonEncode(json))) {
      storage.remove(name); // Better none than an old one.
    }
    return json;
  });
  (T,)? kept;
  if (storage.read(name) case final text?) {
    try {
      kept = (use(jsonDecode(text) as Map<String, Object?>),);
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      // Then only the server counts.
    }
  }
  final json = kept == null
      ? await fresh
      : await fresh.timeout(_patience, onTimeout: () => null);
  return json == null && kept != null ? kept.$1 : use(json);
}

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
///
/// What this device keeps of an account goes when the player signs out or
/// somebody else signs in. It stays when a session ends by itself.
final class const OfflineFallbackAuthRepository({
  required final PlayerAuthRepository remote,
  final AccountDeckCopy? accountDecks,
  final LocalMatchStore? localMatches,
  final List<LocalMatchStore> modeMatches = const [],
  final MatchLogStore? matchLogs,
  final ReplayFlagStore? replayFlags,
  final FindingsStore? findings,
  final CorsairSessionStatus? sessionStatus,
  final SyncedCardListRepository? cardLists,
  final VoidCallback? onSignedOut,
}) implements PlayerAuthRepository {
  /// Creates one that looks after all that [storage] keeps of an account.
  ///
  /// It has to share [accountDecks] with the repository of the decks, so that
  /// an answer that comes after signing out is not kept.
  OfflineFallbackAuthRepository.keeping(
    AppStorage storage, {
    required PlayerAuthRepository remote,
    required AccountDeckCopy accountDecks,
    required SyncedCardListRepository cardLists,
    CorsairSessionStatus? sessionStatus,
    VoidCallback? onSignedOut,
  }) : this(
         remote: remote,
         accountDecks: accountDecks,
         localMatches: LocalMatchStore(storage),
         modeMatches: [
           for (final slot in modeSlots) LocalMatchStore(storage, slot: slot),
         ],
         matchLogs: MatchLogStore(storage),
         replayFlags: ReplayFlagStore(storage),
         findings: FindingsStore(storage),
         sessionStatus: sessionStatus,
         cardLists: cardLists,
         onSignedOut: onSignedOut,
       );

  void _forget() {
    accountDecks?.forget();
    localMatches?.forgetAll();
    for (final matches in modeMatches) {
      matches.forgetAll();
    }
    matchLogs?.forgetAll();
    replayFlags?.forgetAll();
    findings?.forgetAll();
    cardLists?.forgetAccount();
  }

  /// Remembers whether the server answered, whatever it said.
  ApiResult<T> _note<T>(ApiResult<T> result) {
    sessionStatus?.isServerGone = switch (result) {
      Ok() => false,
      Err(:final error) => _isBackendUnavailable(error),
    };
    return result;
  }

  /// Forgets what is here because of [account], which signs in or out. What is
  /// left of another player stays if it finds no room to wait, and so does that of
  /// this one unless [isSafe].
  Future<void> _forgetFor(String? account, {bool isSafe = true}) async {
    final sync = sessionStatus?.sync;
    if (sync == null ||
        account == null ||
        (isSafe && await sync.makeWayFor(account))) {
      _forget();
    } else {
      accountDecks?.forget();
      cardLists?.forgetAccount();
    }
  }

  Future<ApiResult<SessionDto>> _forgetOthers(
    ApiResult<SessionDto> result,
  ) async {
    final owner = accountDecks?.owner;
    if (result case Ok(value: final session)
        when owner != null && owner != session.accountId) {
      await _forgetFor(session.accountId);
    }
    return result;
  }

  @override
  Future<ApiResult<CorsairConfigDto>> loadConfig() async {
    final result = _note(await remote.loadConfig());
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
    final result = _note(await remote.resumeSession());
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
  }) async => await _forgetOthers(
    _note(await remote.signIn(email: email, password: password)),
  );

  @override
  Future<ApiResult<SessionDto>> register({
    required String email,
    required String password,
    required String handle,
    String? inviteCode,
  }) async => await _forgetOthers(
    _note(
      await remote.register(
        email: email,
        password: password,
        handle: handle,
        inviteCode: inviteCode,
      ),
    ),
  );

  @override
  Future<ApiResult<EmptyPayload>> signOut() async {
    final sync = sessionStatus?.sync;
    final account = sessionStatus?.accountId;
    final isSafe = await sync?.beforeSignOut() ?? true;
    final result = _note(await remote.signOut());
    if (result.isOk) {
      await _forgetFor(account, isSafe: isSafe);
      await sync?.signedOut();
      onSignedOut?.call();
    } else {
      sync?.staysSignedIn();
    }
    return result;
  }

  @override
  Future<ApiResult<PlayerProfileDto>> loadProfile() async =>
      _note(await remote.loadProfile());

  @override
  Future<ApiResult<PlayerProfileDto>> updateProfile(
    UpdateProfileRequest request,
  ) => remote.updateProfile(request);

  @override
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request) =>
      remote.changePassword(request);

  @override
  Future<ApiResult<SessionDto>> resetPassword(
    AcceptInviteRequest request,
  ) async {
    final result = await remote.resetPassword(request);
    // A link that has ended is "not found", which does not mean that the server
    // is gone.
    return result.isOk ? await _forgetOthers(_note(result)) : result;
  }
}

/// The decks of the account as the server last had them, to play with when it
/// cannot be reached.
final class AccountDeckCopy(final AppStorage _storage) {
  static const _name = 'account_decks';

  /// Goes up each time the copy is forgotten, so that an answer from before does
  /// not bring it back.
  int get generation => _generation;
  int _generation = 0;

  /// Whose decks these are, or `null` if there is no copy.
  String? get owner => _load()?.owner;

  /// The decks, or none.
  List<SavedDeckDto> get decks => _load()?.decks ?? const [];

  ({String owner, List<SavedDeckDto> decks})? _load() {
    final text = _storage.read(_name);
    if (text == null) {
      return null;
    }
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return (
        owner: json['owner']! as String,
        decks: DeckListResponse.fromJson(json).decks,
      );
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// Keeps [decks] of [owner] instead of the last ones.
  void save(String owner, List<SavedDeckDto> decks) {
    final text = jsonEncode({
      ...DeckListResponse(decks: decks).toJson(),
      'owner': owner,
    });
    if (!_storage.write(_name, text)) {
      _storage.remove(_name); // Better none than old ones.
    }
  }

  /// Forgets the decks.
  void forget() {
    _generation++;
    _storage.remove(_name);
  }
}

/// Wraps a remote [DeckRepository] with a fallback to this device when signed
/// out or when the backend cannot be reached.
///
/// Decks that a player makes without an account are in [local]. Those made for
/// an account while the server could not be reached are apart from them, one
/// place for each account, so that nobody else gets them. Both move to the
/// account as soon as it is signed in and the server answers.
final class OfflineFallbackDeckRepository({
  required final DeckRepository remote,
  required final LocalDeckRepository local,
  required final CorsairSessionStatus sessionStatus,
  final AccountDeckCopy? accountDecks,
  AppStorage? storage,
}) implements DeckRepository {
  static const _copySuffix = ' (offline copy)';
  static const _maxNameLength = 80;

  final AppStorage _storage = storage ?? MemoryAppStorage();
  late final AccountDeckCopy _copy = accountDecks ?? AccountDeckCopy(_storage);

  Future<void>? _moving;

  /// The names that decks from this device have in the account.
  final Map<String, String> _moved = {};

  Map<String, String> _moves = {};

  /// The decks that got another ID in the account since the last call: the old
  /// one and the new one.
  Map<String, String> takeMoves() {
    final moves = _moves;
    _moves = {};
    return moves;
  }

  /// Called when [onlineIdOf] has moved a deck, so that the lists can show it.
  void Function()? onMoved;

  /// The ID that the server knows the deck [id] by, or `null` if it does not have
  /// it. A deck that is only on this device moves to the account first.
  Future<String?> onlineIdOf(String id) async {
    final account = sessionStatus.accountId;
    if (account == null || !_isOnlyHere(id)) {
      return _moves[id] ?? id;
    }
    await _moveToAccount(account);
    if (_isOnlyHere(id)) {
      return null;
    }
    onMoved?.call();
    return _moved[id] ?? id;
  }

  /// Whether the server does not have the deck [id], or not like this. A ready
  /// deck that the player has changed keeps its ID on this device, and the server
  /// would play the unchanged one.
  bool _isOnlyHere(String id) {
    final owner = _owner;
    return [
      ...local.ownDecks,
      if (owner != null) ..._unsentOf(owner).ownDecks,
    ].any((deck) => deck.id == id);
  }

  /// The account that the player uses, also while the server is gone.
  String? get _owner => sessionStatus.accountId ?? _copy.owner;

  LocalDeckRepository _unsentOf(String owner) => LocalDeckRepository(
    catalog: local.catalog,
    initialDecks: const [],
    storage: _storage,
    storageName: 'decks.$owner',
  );

  @override
  Future<ApiResult<List<SavedDeckDto>>> listDecks() async {
    final account = sessionStatus.accountId;
    if (account == null) {
      return await _listOffline();
    }
    final generation = _copy.generation;
    await _moveToAccount(account);
    final result = await remote.listDecks();
    switch (result) {
      case Ok(:final value):
        if (generation == _copy.generation) {
          _copy.save(account, value);
        }
        // With those that the server did not take.
        return Ok([
          ...value,
          ..._unsentOf(account).ownDecks,
          ...local.ownDecks,
          // Everyone can play these online, too.
          ...local.untouchedSeeds,
        ]);
      case Err(:final error)
          when _isBackendUnavailable(error) || error.code == .unauthorized:
        return await _listOffline();
      case Err():
        return result;
    }
  }

  Future<ApiResult<List<SavedDeckDto>>> _listOffline() async {
    final owner = _owner;
    return (await local.listDecks()).map(
      (decks) => [
        if (owner != null) ...[..._copy.decks, ..._unsentOf(owner).ownDecks],
        ...decks,
      ],
    );
  }

  /// One at a time, or the same decks would move twice.
  Future<void> _moveToAccount(String account) =>
      _moving ??= _move(account).whenComplete(() => _moving = null);

  Future<void> _move(String account) async {
    for (final source in [_unsentOf(account), local]) {
      for (final deck in source.ownDecks) {
        if (sessionStatus.accountId != account) {
          return;
        }
        final result = await remote.saveDeck(
          SaveDeckRequest(
            name: deck.name,
            leaderId: deck.leaderId,
            mainDeck: deck.mainDeck,
          ),
        );
        switch (result) {
          case Ok(:final value):
            _moved[deck.id] = _moves[deck.id] = value.id;
            source.forgetOwn(deck.id, ifSavedAt: deck.updatedAt);
          case Err(:final error) when _isBackendUnavailable(error):
            return;
          case Err():
            break;
        }
      }
    }
  }

  @override
  Future<ApiResult<SavedDeckDto>> saveDeck(SaveDeckRequest request) async {
    final account = sessionStatus.accountId;
    if (account == null) {
      return await _saveOffline(request);
    }
    await _moving;
    final generation = _copy.generation;
    final id = request.id;
    final result = await remote.saveDeck(
      _withId(request, id != null && local.isLocalId(id) ? _movedId(id) : id),
    );
    switch (result) {
      case Ok(:final value):
        if (id != null) {
          _unsentOf(account).forgetOwn(id);
          local.forgetOwn(id);
        }
        if (generation == _copy.generation && _copy.owner == account) {
          _copy.save(account, [
            for (final deck in _copy.decks)
              if (deck.id != value.id) deck,
            value,
          ]);
        }
        return result;
      case Err(:final error)
          when error.code == .networkError || error.code == .serviceUnavailable:
        return await _saveOffline(request);
      case Err():
        return result;
    }
  }

  /// A starter deck can be changed again and again, each time as a new deck.
  String? _movedId(String id) => local.isSeedId(id) ? null : _moved[id];

  Future<ApiResult<SavedDeckDto>> _saveOffline(SaveDeckRequest request) {
    final owner = _owner;
    final id = request.id;
    final isLocal = id != null && local.isLocalId(id);
    if (owner == null ||
        (isLocal && local.ownDecks.any((deck) => deck.id == id))) {
      return local.saveDeck(isLocal ? request : _withId(request, null));
    }
    final unsent = _unsentOf(owner);
    if (isLocal && unsent.ownDecks.any((deck) => deck.id == id)) {
      return unsent.saveDeck(request);
    }
    if (id == null || isLocal) {
      return unsent.saveDeck(_withId(request, null));
    }
    // A deck of the account stays as it is on the server, because it can have
    // changed there. What the player saves is a deck of its own.
    final name = request.name.trim();
    const room = _maxNameLength - _copySuffix.length;
    final start = name.length > room ? name.substring(0, room) : name;
    return unsent.saveDeck(_withId(request, null, name: '$start$_copySuffix'));
  }

  static SaveDeckRequest _withId(
    SaveDeckRequest request,
    String? id, {
    String? name,
  }) => SaveDeckRequest(
    id: id,
    name: name ?? request.name,
    leaderId: request.leaderId,
    mainDeck: request.mainDeck,
  );

  @override
  Future<ApiResult<EmptyPayload>> deleteDeck(String id) async {
    await _moving;
    final owner = _owner;
    if (owner != null) {
      final unsent = _unsentOf(owner);
      if (unsent.ownDecks.any((deck) => deck.id == id)) {
        return await unsent.deleteDeck(id);
      }
    }
    final movedId = _moved[id];
    if (local.isLocalId(id) && (movedId == null || local.isSeedId(id))) {
      return await local.deleteDeck(id);
    }
    if (!sessionStatus.isSignedIn) {
      return Err(
        ApiError(
          code: .unauthorized,
          message:
              'This deck is in your account. Connect to the server and sign in '
              'to delete it.',
        ),
      );
    }
    final generation = _copy.generation;
    final remoteId = movedId ?? id;
    final result = await remote.deleteDeck(remoteId);
    if (_copy.owner case final owner?
        when result.isOk && generation == _copy.generation) {
      _copy.save(owner, [
        for (final deck in _copy.decks)
          if (deck.id != remoteId) deck,
      ]);
    }
    return result;
  }
}

/// Wraps a remote [LobbyRepository] so signed-out and offline clients render an
/// empty, error-free lobby and only open live WebSockets while signed in.
final class OfflineFallbackLobbyRepository({
  required final LobbyRepository remote,
  required final CorsairSessionStatus sessionStatus,

  /// The ID of a deck on the server, or `null` if it cannot be played online.
  final Future<String?> Function(String deckId)? _onlineIdOf,
}) implements LobbyRepository {
  this {
    sessionStatus.addListener(_syncLiveSubscription);
  }

  static final ApiError _signInRequired = ApiError(
    code: .unauthorized,
    message: 'Sign in from the Account tab to play online multiplayer.',
  );

  /// Calls [play] with the ID that the server knows the deck [deckId] by.
  Future<ApiResult<T>> _withDeck<T>(
    String deckId,
    Future<ApiResult<T>> Function(String deckId) play,
  ) async {
    if (!sessionStatus.isSignedIn) {
      return Err(_signInRequired);
    }
    final onlineIdOf = _onlineIdOf;
    final id = onlineIdOf == null ? deckId : await onlineIdOf(deckId);
    if (id == null) {
      return Err(
        ApiError(
          code: .validationFailed,
          message:
              'Your account could not get this deck. Try again, or choose '
              'another deck.',
        ),
      );
    }
    return await play(id);
  }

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
  Future<ApiResult<RoomSummaryDto>> createRoom(CreateRoomRequest request) =>
      _withDeck(
        request.deckId,
        (deckId) => remote.createRoom(
          CreateRoomRequest(
            title: request.title,
            visibility: request.visibility,
            allowSpectators: request.allowSpectators,
            allowCoach: request.allowCoach,
            deckId: deckId,
          ),
        ),
      );

  @override
  Future<ApiResult<RoomSummaryDto>> joinRoom(JoinRoomRequest request) =>
      _withDeck(
        request.deckId,
        (deckId) => remote.joinRoom(
          JoinRoomRequest(code: request.code, deckId: deckId),
        ),
      );

  @override
  Future<ApiResult<EmptyPayload>> leaveRoom(String roomId) {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.leaveRoom(roomId);
  }

  @override
  Future<ApiResult<EmptyPayload>> giveUpMatch(String matchId) {
    if (!sessionStatus.isSignedIn) {
      return Future.value(Err(_signInRequired));
    }
    return remote.giveUpMatch(matchId);
  }

  @override
  Future<ApiResult<MatchmakingStatusDto>> enqueue(
    EnqueueMatchmakingRequest request,
  ) => _withDeck(
    request.deckId,
    (deckId) => remote.enqueue(
      EnqueueMatchmakingRequest(mode: request.mode, deckId: deckId),
    ),
  );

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
      Err(:final error) when error.code == .unauthorized => const Ok(null),
      // Without an answer, the match may well go on.
      Err() => result,
    };
  }

  @override
  Future<ApiResult<List<OnlinePlayerDto>>> listOnlinePlayers() async =>
      sessionStatus.isSignedIn
      ? await remote.listOnlinePlayers()
      : const Ok(<OnlinePlayerDto>[]);

  @override
  void sayPlace(PlayerPlace place) => remote.sayPlace(place);

  @override
  Stream<LiveSignal> liveSignals() {
    _syncLiveSubscription();
    return _signals.stream;
  }
}

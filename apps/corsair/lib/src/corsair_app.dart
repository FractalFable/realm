import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_backup/corsair_backup.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_meta/corsair_meta.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_results/corsair_results.dart';
import 'package:corsair_review/corsair_review.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'app_version.dart';
import 'backup_parts.dart';
import 'match_review.dart';
import 'mode_match.dart';
import 'offline_repositories.dart';
import 'page_exit/ask_before_page_exit.dart'
    if (dart.library.js_interop) 'page_exit/ask_before_page_exit_web.dart';
import 'routes.dart';
import 'settings_page.dart';
import 'shared_match.dart';
import 'updates/app_updates.dart';

export 'offline_repositories.dart'
    show
        AccountDeckCopy,
        CardsNotCheckedException,
        CorsairDependencies,
        CorsairSessionStatus,
        OfflineFallbackAuthRepository,
        OfflineFallbackDeckRepository,
        OfflineFallbackLobbyRepository,
        ServerCards,
        defaultCorsairBranding,
        loadServerBranding;
export 'routes.dart' show CorsairRoutes, CorsairTab, SoloMatchLaunchArgs;

/// How wide a window is at least for a [RealmNavRail] instead of a
/// [RealmNavBar].
const double corsairMediumBreakpoint = 600;

/// Root Flutter shell for the Corsair online card battle simulator.
///
/// Wires shared repositories, feature cubits, adaptive navigation,
/// light and dark looks, and hand-written `go_router`
/// routes without embedding domain or engine rules.
class CorsairApp extends StatefulWidget {
  /// Creates a [CorsairApp] with injectable [dependencies].
  const CorsairApp({
    required this.dependencies,
    super.key,
    this.brightness,
    this.initialLocation,
  });

  /// Injectable repositories and optional branding/cleanup hooks.
  final CorsairDependencies dependencies;

  /// Light or dark at the start, or `null` to follow the device.
  final Brightness? brightness;

  /// Where to start, or `null` for the address of the page.
  final String? initialLocation;

  @override
  State<CorsairApp> createState() => _CorsairAppState();
}

class _CorsairAppState extends State<CorsairApp> {
  /// The last one that turned out to be no different from [_activeCatalog].
  CardCatalog? _sameCatalog;
  late CardCatalog _activeCatalog =
      widget.dependencies.initialCatalog ?? buildDefaultCorsairCatalog();
  late final CatalogCubit _catalogCubit;
  late final PlayerAuthCubit _authCubit;
  late final LobbyCubit _lobbyCubit;
  late final CardListsCubit _cardListsCubit;
  late DeckBuilderCubit _deckBuilderCubit;
  late TableCubit _tableCubit;
  late MetaCubit _metaCubit;
  late DeckHelperCubit _deckHelperCubit;
  late LearningCubit _learningCubit;
  late VoyageCubit _voyageCubit;
  late ArenaCubit _arenaCubit;
  late OnlineArenaCubit _onlineArenaCubit;
  late final AppStorage _modeStorage =
      widget.dependencies.storage ?? MemoryAppStorage();
  late final GameSounds _sounds = GameSounds(_modeStorage);
  late final PlayerLooks _looks = PlayerLooks(_modeStorage);

  /// `null` without a server.
  late final MatchSharing? _sharing = switch (widget.dependencies) {
    CorsairDependencies(:final sharedMatches?, :final sessionStatus?) =>
      MatchSharing(
        _modeStorage,
        sharedMatches,
        session: sessionStatus,
        isSignedIn: () => sessionStatus.isSignedIn,
      ),
    _ => null,
  };
  late final CardPictures _cardPictures = CardPictures(
    widget.dependencies.cardPictures ?? MemoryCardPictureStore(),
    nameOf: (number) => _activeCatalog[number]?.name,
    storage: _modeStorage,
  );
  StreamSubscription<DeckBuilderState>? _decksSubscription;
  StreamSubscription<CardListsState>? _ownedSubscription;

  StreamSubscription<CatalogState>? _catalogSubscription;
  StreamSubscription<PlayerAuthState>? _authSubscription;
  StreamSubscription<LobbyState>? _lobbySubscription;
  String? _lastSignedInAccountId;

  /// Another device can have changed the lists while this one was put away.
  late final AppLifecycleListener _lifecycle;

  late final VoidCallback _stopAskingBeforeExit;

  AppBranding get _branding =>
      widget.dependencies.branding ?? defaultCorsairBranding();

  late final GoRouter _router = GoRouter(
    initialLocation: widget.initialLocation,
    overridePlatformDefaultLocation: widget.initialLocation != null,
    onException: (_, _, router) => router.go(CorsairRoutes.lobby),
    routes: [
      GoRoute(
        path: CorsairRoutes.root,
        redirect: (_, _) => CorsairRoutes.lobby,
      ),
      ShellRoute(
        builder: (context, state, child) => _CorsairShell(
          branding: _branding,
          location: state.uri.path,
          onSelectTab: _onSelectTab,
          onRejoin: (matchId) => _router.go(CorsairRoutes.match(matchId)),
          onOpenSettings: (context) => unawaited(
            showSettingsPage(
              context,
              catalog: _activeCatalog,
              onOpenBackup: _openBackup,
            ),
          ),
          child: child,
        ),
        routes: [
          GoRoute(
            path: CorsairRoutes.lobby,
            builder: (context, _) => _LobbyTabView(
              onPlaySolo: _openSoloPlay,
              onPlaySoloWithSetup: _openSoloPlay,
              onPlayGoldfish: _openGoldfishPlay,
              // Without a deck, these go on with the match that was kept.
              onContinueSolo: () => _router.go(CorsairRoutes.playSolo),
              onContinueGoldfish: () => _router.go(CorsairRoutes.playGoldfish),
              onPlayBothSides: () => unawaited(_openBothSides()),
              onContinueBothSides: () =>
                  _router.go(CorsairRoutes.playBothSides),
              isServerGone: () =>
                  widget.dependencies.sessionStatus?.isServerGone ?? false,
              onReconnect: () {
                unawaited(_lobbyCubit.load());
                return _authCubit.bootstrap();
              },
              onOpenMatch: (matchId) =>
                  _router.go(CorsairRoutes.match(matchId)),
              onOpenReplay: (replay) =>
                  _router.go(CorsairRoutes.replay, extra: replay),
              onReviewMatch: (match) =>
                  _router.go(CorsairRoutes.replay, extra: match),
              onOpenResults: () => _router.go(CorsairRoutes.results),
              onOpenDeckBuilder: () => _router.go(CorsairRoutes.decks),
              onOpenSignIn: () => _router.go(CorsairRoutes.auth),
              soloModes: _soloModes,
            ),
          ),
          GoRoute(
            path: CorsairRoutes.results,
            builder: (_, _) =>
                BlocSelector<PlayerAuthCubit, PlayerAuthState, (String?, bool)>(
                  selector: (state) => (
                    _accountIdOf(state),
                    widget.dependencies.sessionStatus?.isServerGone ?? false,
                  ),
                  // The results of one account are nobody else's business.
                  builder: (_, session) => ValueListenableBuilder(
                    valueListenable: _restores,
                    builder: (_, restores, _) => BlocProvider(
                      key: ValueKey((session, restores)),
                      create: (_) {
                        final deps = widget.dependencies;
                        final cubit = ResultsCubit(
                          deps.resultRepository ??
                              FakeResultRepository(
                                onDevice: deps.matchLogs?.results,
                              ),
                          reconnect: _authCubit.bootstrap,
                        );
                        unawaited(cubit.load());
                        return cubit;
                      },
                      child: ResultsScreen(
                        catalog: _activeCatalog,
                        onBack: () => _router.go(CorsairRoutes.lobby),
                      ),
                    ),
                  ),
                ),
          ),
          GoRoute(
            path: CorsairRoutes.learn,
            builder: (context, _) => LearningScreen(
              catalog: _activeCatalog,
              cardBuilder: _modeCard,
              unfinishedMatch: unfinishedModeMatch(
                _modeStorage,
                learningSlot,
                catalog: _activeCatalog,
              ),
              onPlay: (match) =>
                  _router.go(CorsairRoutes.learnMatch, extra: match),
              onSaveDeck: (deck) => unawaited(_saveDeck(context, deck)),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.voyage,
            builder: (_, _) => VoyageScreen(
              cardBuilder: _voyageCard,
              unfinishedFight: unfinishedModeMatch(
                _modeStorage,
                voyageSlot,
                // The cards of the fight, among them the upgraded ones.
                catalog: _voyageCubit.fight?.catalog ?? _activeCatalog,
              ),
              onFight: _openFight,
            ),
          ),
          GoRoute(
            path: CorsairRoutes.arena,
            builder: (context, _) => CardArtScope(
              builder: _smallCardArt,
              child: CardPreviewHost(
                child: ArenaScreen(
                  cardBuilder: (card) => _modeCard(card, isLarge: true),
                  smallCardBuilder: _smallCard,
                  unfinishedMatch: unfinishedModeMatch(
                    _modeStorage,
                    arenaSlot,
                    catalog: _activeCatalog,
                  ),
                  onPlay: _openArenaMatch,
                  onSaveDeck: (deck) => _saveDeck(context, deck),
                  onOpenOnline: () => _router.go(CorsairRoutes.arenaOnline),
                ),
              ),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.arenaOnline,
            builder: (context, _) => CardArtScope(
              builder: _smallCardArt,
              child: CardPreviewHost(
                child: OnlineArenaScreen(
                  // Another one when the cards change.
                  key: ObjectKey(_onlineArenaCubit),
                  cardBuilder: (card) => _modeCard(card, isLarge: true),
                  smallCardBuilder: _smallCard,
                  onOpenMatch: (matchId) =>
                      _router.go(CorsairRoutes.match(matchId)),
                  onSaveDeck: (deck) => _saveDeck(context, deck),
                  onSignIn: () => _router.go(CorsairRoutes.auth),
                  onOpenBots: () => _router.go(CorsairRoutes.arena),
                ),
              ),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.decks,
            builder: (context, _) => _DecksTabView(
              catalog: _activeCatalog,
              onPlaySolo: (deck) => _openSoloPlay(deck: deck),
              onSelectForOnline: (deck) {
                _lobbyCubit.selectDeck(deck.id);
                _router.go(CorsairRoutes.lobby);
              },
              onGetHelp: (deck, format) {
                _deckHelperCubit.open(deck, format: format);
                _router.go(CorsairRoutes.deckHelper);
              },
              onBuild: (leaderId, format) {
                unawaited(
                  _deckHelperCubit.build(leaderId: leaderId, format: format),
                );
                _router.go(CorsairRoutes.deckHelper);
              },
            ),
          ),
          GoRoute(
            path: CorsairRoutes.deckHelper,
            builder: (context, _) => DeckHelperScreen(
              art: (_, card, fallback) => CorsairCardArt(
                card: card,
                catalog: _activeCatalog,
                fallback: fallback,
              ),
              onOpenCard: (card) => unawaited(
                CardDetailSheet.show(
                  context,
                  card: card,
                  catalog: _activeCatalog,
                ),
              ),
              onBack: () => _router.go(CorsairRoutes.decks),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.meta,
            builder: (_, _) => const MetaScreen(),
          ),
          GoRoute(
            path: CorsairRoutes.catalog,
            builder: (_, _) => CatalogScreen(
              headerAction: _CatalogActions(
                onOpenLists: () => _router.go(CorsairRoutes.cardLists),
                onOpenStatistics: () =>
                    _router.go(CorsairRoutes.cardStatistics),
              ),
              cardActions: (card) => CardCountsEditor(
                card: card,
                prices: _activeCatalog.manifest.prices,
              ),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.cardLists,
            builder: (_, _) => CardListsScreen(
              catalog: _activeCatalog,
              onOpenCatalog: () => _router.go(CorsairRoutes.catalog),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.cardStatistics,
            builder: (_, _) => StatisticsScreen(
              catalog: _activeCatalog,
              onOpenCatalog: () => _router.go(CorsairRoutes.catalog),
              cardActions: (card) => CardCountsEditor(
                card: card,
                prices: _activeCatalog.manifest.prices,
              ),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.auth,
            builder: (_, _) => _AccountTabView(
              title: _branding.name,
              onContinueSolo: _openSoloPlay,
            ),
          ),
          GoRoute(
            path: CorsairRoutes.invitePattern,
            builder: (_, state) => _AccountTabView(
              title: _branding.name,
              onContinueSolo: _openSoloPlay,
              inviteCode: state.pathParameters['code'],
            ),
          ),
          GoRoute(
            path: CorsairRoutes.resetPattern,
            builder: (context, state) => CorsairResetPasswordScreen(
              key: ValueKey(state.uri.path),
              token: state.pathParameters['token']!,
              confirmSignOut: () => confirmLeavingDeck(context),
              onDone: _leaveReset,
            ),
          ),
          GoRoute(
            path: CorsairRoutes.profile,
            builder: (_, _) => _AccountTabView(
              title: _branding.name,
              onContinueSolo: _openSoloPlay,
            ),
          ),
        ],
      ),
      GoRoute(
        path: CorsairRoutes.playSolo,
        builder: (_, state) {
          final seed = _seedOf(state);
          final launch = switch (state.extra) {
            final SoloMatchLaunchArgs args => _SoloLaunch(
              deck: args.playerDeck,
              opponentDeck: args.opponentDeck,
              difficulty: args.difficulty,
              style: args.style,
              seed: seed,
            ),
            final DeckList deck => _SoloLaunch(deck: deck, seed: seed),
            _ => _SoloLaunch(resume: seed == null, seed: seed),
          };
          return _TableRouteScreen(
            launch: launch,
            resolveDefaultDeck: _resolveActiveDeck,
            resolvePlayerHandle: _resolvePlayerHandle,
            storage: _modeStorage,
            onBack: _exitTable,
          );
        },
      ),
      GoRoute(
        path: CorsairRoutes.learnMatch,
        // Without a chosen Leader there is nothing to play.
        redirect: (_, _) =>
            _learningCubit.match() == null ? CorsairRoutes.learn : null,
        builder: (_, state) =>
            ModeMatchPage(open: () => _learningTable(state.extra)),
      ),
      GoRoute(
        path: CorsairRoutes.voyageFight,
        redirect: (_, _) =>
            _voyageCubit.fight == null ? CorsairRoutes.voyage : null,
        builder: (_, state) =>
            ModeMatchPage(open: () => _voyageTable(state.extra)),
      ),
      GoRoute(
        path: CorsairRoutes.arenaMatch,
        redirect: (_, _) =>
            _arenaCubit.match == null ? CorsairRoutes.arena : null,
        builder: (_, state) =>
            ModeMatchPage(open: () => _arenaTable(state.extra)),
      ),
      GoRoute(
        path: CorsairRoutes.playGoldfish,
        builder: (_, state) => _TableRouteScreen(
          launch: switch (state.extra) {
            final DeckList deck => _GoldfishLaunch(
              deck: deck,
              seed: _seedOf(state),
            ),
            _ => _GoldfishLaunch(
              resume: _seedOf(state) == null,
              seed: _seedOf(state),
            ),
          },
          resolveDefaultDeck: _resolveActiveDeck,
          resolvePlayerHandle: _resolvePlayerHandle,
          storage: _modeStorage,
          onBack: _exitTable,
        ),
      ),
      GoRoute(
        path: CorsairRoutes.playBothSides,
        builder: (_, state) => _TableRouteScreen(
          launch: _BothSidesLaunch(
            setup: switch (state.extra) {
              final BothSidesSetupDraft setup => setup,
              _ => null,
            },
            seed: _seedOf(state),
          ),
          resolveDefaultDeck: _resolveActiveDeck,
          resolvePlayerHandle: _resolvePlayerHandle,
          storage: _modeStorage,
          onBack: _exitTable,
        ),
      ),
      GoRoute(
        path: CorsairRoutes.playWatch,
        // Nothing of the match is kept, so there is none after a reload.
        redirect: (_, state) =>
            state.extra is WatchSetupDraft ? null : CorsairRoutes.lobby,
        builder: (_, state) => _TableRouteScreen(
          launch: _WatchLaunch(state.extra! as WatchSetupDraft),
          resolveDefaultDeck: _resolveActiveDeck,
          resolvePlayerHandle: _resolvePlayerHandle,
          storage: _modeStorage,
          onBack: _exitTable,
        ),
      ),
      GoRoute(
        path: CorsairRoutes.matchPattern,
        builder: (context, state) {
          final matchId = state.pathParameters['matchId'] ?? '';
          if (widget.dependencies
              case CorsairDependencies(:final sharedMatches?)
              when isSharedMatchId(matchId)) {
            return WatchedMatchScreen(
              key: ValueKey(matchId),
              matchId: matchId,
              repository: sharedMatches,
              catalog: _activeCatalog,
              storage: _modeStorage,
              onBack: _exitTable,
            );
          }
          // After a reload, the arena is heard of only later.
          return BlocSelector<OnlineArenaCubit, OnlineArenaState, bool>(
            selector: (_) => _onlineArenaCubit.hasMatch(matchId),
            builder: (context, isArena) => _TableRouteScreen(
              launch: _OnlineMatchLaunch(matchId: matchId),
              resolveDefaultDeck: _resolveActiveDeck,
              resolvePlayerHandle: _resolvePlayerHandle,
              storage: _modeStorage,
              onBack: () =>
                  _exitTable(to: isArena ? CorsairRoutes.arenaOnline : null),
              onLeft: () => unawaited(_lobbyCubit.refreshActiveMatch()),
              exitLabel: isArena ? 'Return to Arena' : null,
              // Instead of the match that is over, so that the browser's way
              // back does not lead there and forward again.
              onRematch: (matchId) => Router.neglect(
                context,
                () => _router.go(CorsairRoutes.match(matchId)),
              ),
            ),
          );
        },
      ),
      GoRoute(
        path: CorsairRoutes.replay,
        builder: (_, state) => _TableRouteScreen(
          launch: _ReplayLaunch(
            replay: state.extra is MatchReplayResponse
                ? state.extra! as MatchReplayResponse
                : null,
            played: state.extra is MatchRecord
                ? state.extra! as MatchRecord
                : null,
          ),
          resolveDefaultDeck: _resolveActiveDeck,
          resolvePlayerHandle: _resolvePlayerHandle,
          storage: _modeStorage,
          onBack: _exitTable,
        ),
      ),
    ],
  );

  @override
  void initState() {
    super.initState();
    final deps = widget.dependencies;
    _catalogCubit = CatalogCubit(deps.catalogRepository);
    _authCubit = PlayerAuthCubit(deps.authRepository);
    _lobbyCubit = LobbyCubit(deps.lobbyRepository);
    _lobbySubscription = _lobbyCubit.stream.listen(_onLobbyStateChanged);
    _cardListsCubit = CardListsCubit(
      deps.cardListRepository,
      resumeSession: _authCubit.resume,
    );
    _deckBuilderCubit = DeckBuilderCubit(
      repository: deps.deckRepository,
      catalog: _activeCatalog,
    );
    _tableCubit = TableCubit(
      catalog: _activeCatalog,
      onlineRepository: deps.matchRepository,
      matchReplays: deps.matchReplays,
      localMatches: deps.localMatches,
      matchLogs: deps.matchLogs,
      flagStore: deps.replayFlags,
      appVersion: appVersion,
      openBotThinker: deps.openBot,
      playerLooks: _looks,
      matchPictures: deps.matchPictures,
      opponentStepInterval: opponentStepInterval,
    );
    _metaCubit = _newMetaCubit(_deckBuilderCubit);
    _deckHelperCubit = _newDeckHelperCubit(_deckBuilderCubit);
    _learningCubit = _newLearningCubit(_activeCatalog);
    _voyageCubit = _newVoyageCubit(_activeCatalog);
    _arenaCubit = _newArenaCubit(_activeCatalog);
    _onlineArenaCubit = _newOnlineArenaCubit(_activeCatalog);

    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_cardListsCubit.refresh());
        // The player can have put files into the folder.
        unawaited(_cardPictures.refresh());
      },
      onExitRequested: _askBeforeExit,
    );
    _stopAskingBeforeExit = askBeforePageExit(
      () => _deckBuilderCubit.hasWorkToLose,
    );
    _catalogSubscription = _catalogCubit.stream.listen(_onCatalogStateChanged);
    _authSubscription = _authCubit.stream.listen(_onAuthStateChanged);

    if (deps.deckRepository case final OfflineFallbackDeckRepository decks) {
      decks.onMoved = () => unawaited(_deckBuilderCubit.load());
    }
    _router.routerDelegate.addListener(_sayPlace);
    unawaited(_catalogCubit.load());
    unawaited(_authCubit.bootstrap());
    unawaited(_deckBuilderCubit.load());
    unawaited(_lobbyCubit.load());
    unawaited(_cardListsCubit.load());
  }

  PlayerPlace? _place;

  /// Whether the app can start again without a question: nothing would be lost,
  /// and the player waits for nobody.
  bool _mayRestart() {
    final navigator = _router.routerDelegate.navigatorKey.currentState;
    return CorsairRoutes.canOpenAgain(_router.state.uri.path) &&
        // Not with a dialog on top of the page.
        navigator != null &&
        !navigator.canPop() &&
        !_deckBuilderCubit.hasWorkToLose &&
        !_onlineArenaCubit.isWaiting &&
        // Nobody keeps what these have found.
        switch (_metaCubit.state) {
          MetaState(:final report, :final improvements, :final isRunning) =>
            !isRunning && report == null && improvements.isEmpty,
        } &&
        switch (_deckHelperCubit.state) {
          DeckHelperState(:final advice, :final isRunning) =>
            !isRunning && advice == null,
        } &&
        switch (_lobbyCubit.state) {
          LobbyReady(:final queueStatus, :final rooms) =>
            !queueStatus.inQueue &&
                !rooms.any((room) => room.isHost && room.status == .waiting),
          _ => true,
        };
  }

  /// Lets the others in the lobby know where the player is.
  void _sayPlace() {
    final path = _router.routerDelegate.currentConfiguration.uri.path;
    final place = CorsairRoutes.placeOf(path);
    if (place == _place) return;
    if (_place case .table || .solo) {
      // It was not offered during the match.
      unawaited(AppUpdatesScope.maybeOf(context)?.check());
    }
    _place = place;
    widget.dependencies.lobbyRepository.sayPlace(place);
  }

  bool _isAskingBeforeExit = false;

  /// Asks about unsaved changes when the window of the app closes. A page in a
  /// browser cannot do that, so there the browser asks ([askBeforePageExit]).
  Future<AppExitResponse> _askBeforeExit() async {
    final context = _router.routerDelegate.navigatorKey.currentContext;
    if (context == null || _isAskingBeforeExit) {
      return context == null ? .exit : .cancel;
    }
    _isAskingBeforeExit = true;
    try {
      return await confirmLeavingDeck(context) ? .exit : .cancel;
    } finally {
      _isAskingBeforeExit = false;
    }
  }

  LearningCubit _newLearningCubit(CardCatalog catalog) => LearningCubit(
    course: LearningCourse(catalog, learningPathsOf(catalog)),
    store: LearningStore(_modeStorage, packId: learningPackOf(catalog)),
  );

  VoyageCubit _newVoyageCubit(CardCatalog catalog) => VoyageCubit(
    engine: VoyageEngine(catalog),
    store: VoyageStore(_modeStorage),
  );

  ArenaCubit _newArenaCubit(CardCatalog catalog) =>
      ArenaCubit(engine: ArenaEngine(catalog), store: ArenaStore(_modeStorage));

  OnlineArenaCubit _newOnlineArenaCubit(
    CardCatalog catalog, {
    bool wasWaiting = false,
  }) => OnlineArenaCubit(
    wasWaiting: wasWaiting,
    engine: ArenaEngine(catalog),
    repository:
        widget.dependencies.onlineArenaRepository ??
        FakeOnlineArenaRepository(),
    onMatchFound: _openMatch,
    reconnect: _authCubit.bootstrap,
  );

  /// Lets the player choose two bots, and shows how they play each other.
  Future<void> _openWatch() async {
    final context = _router.routerDelegate.navigatorKey.currentContext;
    if (context == null) {
      return;
    }
    final draft = await showWatchSetupDialog(
      context,
      catalog: _activeCatalog,
      ownDecks: _ownDecks,
      initialDeck: _resolveActiveDeck(),
    );
    if (draft != null && mounted) {
      _router.go(CorsairRoutes.playWatch, extra: draft);
    }
  }

  /// Lets the player choose two decks, and play both of them.
  Future<void> _openBothSides() async {
    final context = _router.routerDelegate.navigatorKey.currentContext;
    if (context == null) {
      return;
    }
    final draft = await showBothSidesSetupDialog(
      context,
      catalog: _activeCatalog,
      ownDecks: _ownDecks,
      initialDeck: _resolveActiveDeck(),
    );
    if (draft != null && mounted) {
      _router.go(CorsairRoutes.playBothSides, extra: draft);
    }
  }

  List<DeckList> get _ownDecks => [
    if (_deckBuilderCubit.state case DeckBuilderReady(:final decks))
      for (final saved in decks)
        DeckList(
          name: saved.name,
          leaderId: saved.leaderId,
          mainDeck: saved.mainDeck,
        ),
  ];

  List<SoloMode> get _soloModes => [
    if (_voyageCubit.state is! VoyageUnavailable)
      SoloMode(
        name: 'voyage',
        scene: .voyage,
        label: 'Voyage',
        hint: 'Cross three seas and build a deck that breaks all the rules.',
        onOpen: () => _router.go(CorsairRoutes.voyage),
      ),
    if (_arenaCubit.state is! ArenaUnavailable)
      SoloMode(
        name: 'arena',
        scene: .arena,
        label: 'Arena',
        hint: 'Draft a deck card by card, and see how often it beats bots or people.',
        onOpen: () => _router.go(CorsairRoutes.arena),
      ),
    if (_learningCubit.course.plans.isNotEmpty)
      SoloMode(
        name: 'learn',
        scene: .route,
        label: 'Learning Path',
        hint: 'New here? Learn the cards step by step and build your deck.',
        onOpen: () => _router.go(CorsairRoutes.learn),
      ),
    SoloMode(
      name: 'watch',
      scene: .duel,
      label: 'Watch Bots',
      hint: 'Pick two decks and watch the computer play them.',
      onOpen: () => unawaited(_openWatch()),
    ),
  ];

  /// The whole picture of [card], or a drawn one with its text.
  Widget _modeCard(CardDefinition card, {bool isLarge = false}) => Builder(
    builder: (context) {
      void open() => unawaited(
        CardDetailSheet.show(context, card: card, catalog: _activeCatalog),
      );
      return _hasPicture(context, card)
          ? AspectRatio(
              aspectRatio: cardAspectRatio,
              child: CorsairCardTile(
                card: card,
                catalog: _activeCatalog,
                onTap: open,
              ),
            )
          : CorsairCardFrame(
              card: card,
              catalog: _activeCatalog,
              compact: !isLarge,
              showsAllText: isLarge,
              onTap: open,
            );
    },
  );

  /// A card for a place where many have to be in sight. The mouse pointer or a
  /// tap makes it large. It needs a [CardPreviewHost] and a [CardArtScope].
  Widget _smallCard(CardDefinition card) => Builder(
    builder: (context) => MergeSemantics(
      child: Semantics(
        label: card.nameWithId,
        child: PreviewOnHover(
          card: PreviewedCard(definition: card, words: _activeCatalog.words),
          child: RealmPressable(
            onPressed: () => unawaited(
              CardDetailSheet.show(
                context,
                card: card,
                catalog: _activeCatalog,
              ),
            ),
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (_, box) => LargeCard(
                  definition: card,
                  words: _activeCatalog.words,
                  width: box.maxWidth,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _smallCardArt(
    BuildContext context,
    CardDefinition card,
    Widget fallback,
  ) => CorsairCardArt(card: card, catalog: _activeCatalog, fallback: fallback);

  bool _hasPicture(BuildContext context, CardDefinition card) =>
      _activeCatalog.imageUriFor(card) != null ||
      CardPicturesScope.maybeOf(context)
              ?.imageOf(CardPictures.numberOf(card)) !=
          null;

  /// The whole picture of [card], with what its upgrades change on top of it.
  Widget _voyageCard(CardDefinition card) {
    final words = _activeCatalog.words;
    Widget art(BuildContext context, CardDefinition card, Widget fallback) =>
        CorsairCardArt(card: card, catalog: _activeCatalog, fallback: fallback);
    return Builder(
      builder: (context) {
        // The drawn frame has all numbers and more text than a drawn picture.
        if (!_hasPicture(context, card)) {
          return _modeCard(card, isLarge: true);
        }
        return MergeSemantics(
          child: RealmPressable(
            onPressed: () => unawaited(
              showCardInspectorDialog(
                context,
                definition: card,
                words: words,
                artBuilder: art,
              ),
            ),
            child: LayoutBuilder(
              builder: (_, box) => LargeCard(
                definition: card,
                words: words,
                width: box.maxWidth,
                artBuilder: art,
              ),
            ),
          ),
        );
      },
    );
  }

  /// The table for the match that the learning screen chose, which is [extra].
  /// It is missing after the page was loaded again, and is an old one if the
  /// player comes back to it with the browser.
  ModeMatchScreen _learningTable(Object? extra) {
    final open = _learningCubit.match()!;
    final match = extra is LearningMatch ? extra : open;
    final pack = learningPackOf(_activeCatalog);
    return ModeMatchScreen(
      openBotThinker: widget.dependencies.openBot,
      storage: _modeStorage,
      playerHandle: _resolvePlayerHandle(),
      onlyContinues: extra == null || match.name != open.name,
      match: ModeMatch(
        name: match.name,
        slot: learningSlot,
        mode: .learning,
        lesson: match.help,
        appCatalog: _activeCatalog,
        catalog: _activeCatalog,
        deck: match.deck,
        opponentDeck: match.opponentDeck,
        opponentName: _activeCatalog.require(match.opponentDeck.leaderId).name,
        difficulty: match.difficulty,
        terms: MatchTerms(
          freeDecks: true,
          p1: SeatTerms(extraCards: match.extraCards),
        ),
      ),
      onEnded: (_, {required won}) {
        if (learningPackOf(_activeCatalog) == pack) {
          _learningCubit.matchEnded(match.name, won: won);
        } else {
          // Other cards came during the match, with paths of their own.
          LearningStore(
            _modeStorage,
            packId: pack,
          ).addResult(match.name, won: won);
        }
      },
      onLeave: () => _router.go(CorsairRoutes.learn),
      leaveLabel: 'Return to Learning Path',
    );
  }

  void _openFight(VoyageFight fight) {
    // Another tab can have been faster. Then the screen shows that now.
    _voyageCubit.act((run) => run);
    if (_voyageCubit.fight?.id == fight.id) {
      _router.go(CorsairRoutes.voyageFight, extra: fight);
    }
  }

  /// The table for the fight that the voyage screen opened, which is [extra].
  /// See [_learningTable].
  ModeMatchScreen _voyageTable(Object? extra) {
    final voyage = _voyageCubit;
    final open = voyage.fight!;
    final fight = extra is VoyageFight ? extra : open;
    return ModeMatchScreen(
      openBotThinker: widget.dependencies.openBot,
      storage: _modeStorage,
      playerHandle: _resolvePlayerHandle(),
      onlyContinues: extra == null || fight.id != open.id,
      match: ModeMatch(
        name: fight.id,
        slot: voyageSlot,
        mode: .voyage,
        appCatalog: _activeCatalog,
        catalog: fight.catalog,
        deck: fight.playerDeck,
        opponentDeck: fight.opponentDeck,
        opponentName: fight.opponent.name,
        difficulty: fight.difficulty,
        terms: fight.terms,
        treasures: fight.playerTreasures,
        opponentTreasures: fight.opponentTreasures,
        seed: fight.seed,
      ),
      onEnded: (end, {required won}) {
        voyage.fightEnded(
          fight.id,
          hasWon: won,
          lifeLeft: end.bottomBoard.lifeCount,
        );
        if (voyage != _voyageCubit) {
          // Other cards came during the fight. Look again at what is kept.
          _voyageCubit.act((run) => run);
        }
      },
      onLeave: () => _router.go(CorsairRoutes.voyage),
      leaveLabel: 'Return to Voyage',
    );
  }

  void _openArenaMatch(ArenaMatch match) {
    // Another tab can have been faster. Then the screen shows that now.
    _arenaCubit.act((run) => run);
    if (_arenaCubit.match?.id == match.id) {
      _router.go(CorsairRoutes.arenaMatch, extra: match);
    }
  }

  /// The table for the match that the arena screen opened, which is [extra].
  /// See [_learningTable].
  ModeMatchScreen _arenaTable(Object? extra) {
    final arena = _arenaCubit;
    final open = arena.match!;
    final match = extra is ArenaMatch ? extra : open;
    return ModeMatchScreen(
      openBotThinker: widget.dependencies.openBot,
      storage: _modeStorage,
      playerHandle: _resolvePlayerHandle(),
      onlyContinues: extra == null || match.id != open.id,
      match: ModeMatch(
        name: match.id,
        slot: arenaSlot,
        mode: .arena,
        appCatalog: _activeCatalog,
        catalog: arena.engine.catalog,
        deck: match.deck,
        opponentDeck: match.opponentDeck,
        opponentName: arena.engine.catalog
            .require(match.opponentDeck.leaderId)
            .nameWithId,
        difficulty: match.difficulty,
        terms: match.terms,
        seed: match.seed,
      ),
      onEnded: (_, {required won}) {
        arena.matchEnded(match.id, hasWon: won);
        if (arena != _arenaCubit) {
          // Other cards came during the match. Look again at what is kept.
          _arenaCubit.act((run) => run);
        }
      },
      onLeave: () => _router.go(CorsairRoutes.arena),
      leaveLabel: 'Return to Arena',
    );
  }

  /// Returns whether it worked, which the player sees either way.
  Future<bool> _saveDeck(BuildContext context, DeckList deck) async {
    final toasts = RealmToasts.of(context);
    final problem = await _deckBuilderCubit.addDeck(deck);
    toasts.show(
      problem == null
          ? '"${deck.name}" is in your decks.'
          : 'The deck was not saved. $problem',
    );
    return problem == null;
  }

  /// A helper that knows which cards the player owns.
  DeckHelperCubit _newDeckHelperCubit(DeckBuilderCubit decks) {
    final helper = DeckHelperCubit(
      catalog: decks.catalog,
      saveDeck: decks.addDeck,
    );
    void tell(CardListsState state) => helper.setOwned(switch (state) {
      CardListsReady(:final lists) => lists.ownedByBase,
      CardListsLoading() || CardListsFailure() => null,
    });
    tell(_cardListsCubit.state);
    unawaited(_ownedSubscription?.cancel());
    _ownedSubscription = _cardListsCubit.stream.listen(tell);
    return helper;
  }

  /// A simulator that follows the saved decks of [decks].
  MetaCubit _newMetaCubit(DeckBuilderCubit decks) {
    final meta = MetaCubit(catalog: decks.catalog, saveDeck: decks.addDeck);
    unawaited(_decksSubscription?.cancel());
    _decksSubscription = decks.stream.listen((state) {
      if (state is DeckBuilderReady) {
        if (widget.dependencies.deckRepository
            case final OfflineFallbackDeckRepository repository) {
          for (final MapEntry(:key, :value) in repository.takeMoves().entries) {
            _lobbyCubit.followDeck(from: key, to: value);
          }
        }
        meta.setDecks([
          for (final saved in state.decks)
            (id: saved.id, deck: saved.toDeckList()),
        ]);
      }
    });
    return meta;
  }

  @override
  void dispose() {
    if (widget.dependencies.deckRepository
        case final OfflineFallbackDeckRepository decks) {
      decks.onMoved = null;
    }
    unawaited(_catalogSubscription?.cancel());
    unawaited(_lobbySubscription?.cancel());
    unawaited(_authSubscription?.cancel());
    unawaited(_decksSubscription?.cancel());
    unawaited(_ownedSubscription?.cancel());
    _lifecycle.dispose();
    _stopAskingBeforeExit();
    _router.dispose();
    _sharing?.dispose();
    _sounds.dispose();
    _looks.dispose();
    _cardPictures.dispose();
    _restores.dispose();
    unawaited(_catalogCubit.close());
    unawaited(_authCubit.close());
    unawaited(_lobbyCubit.close());
    unawaited(_cardListsCubit.close());
    unawaited(_deckBuilderCubit.close());
    unawaited(_tableCubit.close());
    unawaited(_metaCubit.close());
    unawaited(_deckHelperCubit.close());
    unawaited(_learningCubit.close());
    unawaited(_voyageCubit.close());
    unawaited(_arenaCubit.close());
    unawaited(_onlineArenaCubit.close());
    widget.dependencies.onDispose?.call();
    super.dispose();
  }

  void _onCatalogStateChanged(CatalogState state) {
    if (state is! CatalogReady) {
      return;
    }
    if (identical(state.catalog, _activeCatalog) ||
        identical(state.catalog, _sameCatalog)) {
      return;
    }
    if (jsonEncode(state.catalog.packs) == jsonEncode(_activeCatalog.packs) &&
        state.catalog.manifest.resourceLabel ==
            _activeCatalog.manifest.resourceLabel) {
      _sameCatalog = state.catalog;
      return;
    }
    final oldDecks = _deckBuilderCubit;
    final oldTable = _tableCubit;
    final oldMeta = _metaCubit;
    final oldHelper = _deckHelperCubit;
    final oldLearning = _learningCubit;
    final oldVoyage = _voyageCubit;
    final oldArena = _arenaCubit;
    final oldOnlineArena = _onlineArenaCubit;
    final deps = widget.dependencies;
    final nextCatalog = state.catalog;
    final nextDecks = DeckBuilderCubit(
      repository: deps.deckRepository,
      catalog: nextCatalog,
      openDeck: oldDecks.openDeck,
    );
    final nextTable = TableCubit(
      catalog: nextCatalog,
      onlineRepository: deps.matchRepository,
      matchReplays: deps.matchReplays,
      localMatches: deps.localMatches,
      matchLogs: deps.matchLogs,
      flagStore: deps.replayFlags,
      appVersion: appVersion,
      openBotThinker: deps.openBot,
      playerLooks: _looks,
      matchPictures: deps.matchPictures,
      opponentStepInterval: opponentStepInterval,
    );
    setState(() {
      _activeCatalog = nextCatalog;
      _sameCatalog = null;
      _deckBuilderCubit = nextDecks;
      _tableCubit = nextTable;
      _metaCubit = _newMetaCubit(nextDecks);
      _deckHelperCubit = _newDeckHelperCubit(nextDecks);
      _learningCubit = _newLearningCubit(nextCatalog);
      _voyageCubit = _newVoyageCubit(nextCatalog);
      _arenaCubit = _newArenaCubit(nextCatalog);
      _onlineArenaCubit = _newOnlineArenaCubit(
        nextCatalog,
        wasWaiting: oldOnlineArena.isWaiting,
      );
    });
    unawaited(oldDecks.close());
    unawaited(oldTable.close());
    unawaited(oldMeta.close());
    unawaited(oldHelper.close());
    unawaited(oldLearning.close());
    unawaited(oldVoyage.close());
    unawaited(oldArena.close());
    unawaited(oldOnlineArena.close());
    unawaited(nextDecks.load());
    if (_authCubit.state is! PlayerAuthLoading) {
      unawaited(_onlineArenaCubit.load());
    }
  }

  static String? _accountIdOf(PlayerAuthState state) => switch (state) {
    PlayerAuthSignedIn(:final session) => session.accountId,
    PlayerAuthSignedOut() || PlayerAuthLoading() => null,
  };

  void _onAuthStateChanged(PlayerAuthState state) {
    final nextAccountId = _accountIdOf(state);
    final isSignedIn = nextAccountId != null;
    final hadAccount = _lastSignedInAccountId != null;
    widget.dependencies.sessionStatus?.accountId = nextAccountId;

    if (nextAccountId == _lastSignedInAccountId) {
      // Now it is clear that nobody is signed in, or whether there is a server.
      if (state is! PlayerAuthLoading &&
          _onlineArenaCubit.state is! OnlineArenaReady) {
        unawaited(_onlineArenaCubit.load());
      }
      return;
    }
    _lastSignedInAccountId = nextAccountId;
    if (isSignedIn &&
        _router.routerDelegate.currentConfiguration.fullPath ==
            CorsairRoutes.invitePattern) {
      // The invite is used up, so signing out should not lead back to it.
      _router.go(CorsairRoutes.profile);
    }
    _metaCubit.reset();
    _deckHelperCubit.reset();
    // A deck made before signing in stays open, but nobody gets to see one of
    // the account that was signed in before.
    unawaited(_deckBuilderCubit.load(keepsChanges: !hadAccount));
    unawaited(_lobbyCubit.load());
    unawaited(_cardListsCubit.load());
    unawaited(_onlineArenaCubit.load());
  }

  /// The player's own match that goes on, as far as the lobby knows.
  String? _ownMatchId;

  void _onLobbyStateChanged(LobbyState state) {
    _openFoundMatch(state);
    if (state is! LobbyReady) {
      return;
    }
    final before = _ownMatchId;
    _ownMatchId = state.activeMatch?.matchId;
    if (before != null && before != _ownMatchId) {
      // The match of the run can be over without the player at the table.
      if (_onlineArenaCubit.state case OnlineArenaReady(:final matchId)
          when matchId == before) {
        unawaited(_onlineArenaCubit.refresh());
      }
    }
  }

  /// Opens the match of a player who waits for an opponent on another page than
  /// the lobby, which opens it by itself. Their time already runs.
  void _openFoundMatch(LobbyState state) {
    if (state case LobbyReady(activeMatchId: final matchId?)
        when _router.state.matchedLocation != CorsairRoutes.lobby) {
      _lobbyCubit.clearActiveMatch();
      _openMatch(matchId);
    }
  }

  /// Opens the table of the match, unless the player sits there already.
  void _openMatch(String matchId) {
    final page = CorsairRoutes.match(matchId);
    if (_router.state.uri.path != page) {
      _router.go(page);
    }
  }

  /// Opens the profile, which is also for signing in, unless the player went
  /// to another page before the server answered.
  void _leaveReset() {
    if (mounted &&
        _router.routerDelegate.currentConfiguration.fullPath ==
            CorsairRoutes.resetPattern) {
      _router.go(CorsairRoutes.profile);
    }
  }

  void _onSelectTab(CorsairTab tab) {
    switch (tab) {
      case .lobby:
        _router.go(CorsairRoutes.lobby);
      case .decks:
        _router.go(CorsairRoutes.decks);
      case .meta:
        _router.go(CorsairRoutes.meta);
      case .catalog:
        _router.go(CorsairRoutes.catalog);
      case .account:
        final isSignedIn = _authCubit.state is PlayerAuthSignedIn;
        _router.go(isSignedIn ? CorsairRoutes.profile : CorsairRoutes.auth);
    }
  }

  void _openBackup(BuildContext context) {
    final deps = widget.dependencies;
    unawaited(
      showBackupDialog(
        context,
        parts: corsairBackupParts(
          storage: _modeStorage,
          catalog: _activeCatalog,
          decks: deps.deckRepository,
          cardLists: deps.cardListRepository,
          looks: _looks,
          cardPictures: _cardPictures,
        ),
        onRestored: _onRestored,
      ),
    );
  }

  /// How often a backup came back. The win rates are read again then.
  final _restores = ValueNotifier(0);

  /// Shows what a backup has put into the storage.
  void _onRestored() {
    if (!mounted) {
      return;
    }
    final oldLearning = _learningCubit;
    final oldVoyage = _voyageCubit;
    final oldArena = _arenaCubit;
    setState(() {
      _learningCubit = _newLearningCubit(_activeCatalog);
      _voyageCubit = _newVoyageCubit(_activeCatalog);
      _arenaCubit = _newArenaCubit(_activeCatalog);
    });
    _restores.value++;
    unawaited(oldLearning.close());
    unawaited(oldVoyage.close());
    unawaited(oldArena.close());
    unawaited(_deckBuilderCubit.load());
    unawaited(_cardListsCubit.load());
  }

  void _openSoloPlay({
    DeckList? deck,
    DeckList? opponentDeck,
    BotDifficulty difficulty = .planning,
    BotStyle style = .balanced,
  }) {
    _router.go(
      CorsairRoutes.playSolo,
      extra: SoloMatchLaunchArgs(
        playerDeck: deck ?? _resolveActiveDeck(),
        opponentDeck: opponentDeck,
        difficulty: difficulty,
        style: style,
      ),
    );
  }

  void _openGoldfishPlay({DeckList? deck}) {
    _router.go(CorsairRoutes.playGoldfish, extra: deck ?? _resolveActiveDeck());
  }

  /// The deal that the address asks for, as in `/play/solo?seed=42`. The same
  /// number gives the same cards again.
  int? _seedOf(GoRouterState state) =>
      int.tryParse(state.uri.queryParameters['seed'] ?? '');

  void _exitTable({String? to}) {
    unawaited(_tableCubit.reset());
    _router.go(to ?? CorsairRoutes.lobby);
  }

  DeckList _resolveActiveDeck() {
    if (_deckBuilderCubit.state case final DeckBuilderReady ready) {
      if (ready.isLegal) {
        return ready.toDeckList();
      }
      for (final saved in ready.decks) {
        if (saved.isValid) {
          final candidate = DeckList(
            name: saved.name,
            leaderId: saved.leaderId,
            mainDeck: saved.mainDeck,
          );
          if (validateDeck(candidate, _activeCatalog).isEmpty) {
            return candidate;
          }
        }
      }
    }
    return _starterDeck(_activeCatalog);
  }

  String _resolvePlayerHandle() => switch (_authCubit.state) {
    PlayerAuthSignedIn(:final profile) => profile.handle,
    PlayerAuthSignedOut() || PlayerAuthLoading() => 'You',
  };

  @override
  Widget build(BuildContext context) {
    final deps = widget.dependencies;
    final branding = _branding;

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<CatalogRepository>.value(
          value: deps.catalogRepository,
        ),
        RepositoryProvider<DeckRepository>.value(value: deps.deckRepository),
        RepositoryProvider<PlayerAuthRepository>.value(
          value: deps.authRepository,
        ),
        RepositoryProvider<LobbyRepository>.value(value: deps.lobbyRepository),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<CatalogCubit>.value(value: _catalogCubit),
          BlocProvider<PlayerAuthCubit>.value(value: _authCubit),
          BlocProvider<LobbyCubit>.value(value: _lobbyCubit),
          BlocProvider<CardListsCubit>.value(value: _cardListsCubit),
          BlocProvider<DeckBuilderCubit>.value(value: _deckBuilderCubit),
          BlocProvider<TableCubit>.value(value: _tableCubit),
          BlocProvider<MetaCubit>.value(value: _metaCubit),
          BlocProvider<DeckHelperCubit>.value(value: _deckHelperCubit),
          BlocProvider<LearningCubit>.value(value: _learningCubit),
          BlocProvider<VoyageCubit>.value(value: _voyageCubit),
          BlocProvider<ArenaCubit>.value(value: _arenaCubit),
          BlocProvider<OnlineArenaCubit>.value(value: _onlineArenaCubit),
        ],
        child: _withSharing(
          SoundScope(
            sounds: _sounds,
            child: LookScope(
              looks: _looks,
              child: CardPicturesScope(
                pictures: _cardPictures,
                child: Builder(
                  builder: (context) {
                    final look = LookScope.of(context);
                    final own = CardPicturesScope.maybeOf(context);
                    return OwnCardPictures(
                      pictureOf: (card) =>
                          own?.imageOf(CardPictures.numberOf(card)),
                      actionsFor: (card) => CardPictureActions(card: card),
                      child: StandardColor(
                        color: Color(branding.primaryColorArgb),
                        child: EnergyPictureScope(
                          picture: _energyPicture(context),
                          child: UpdateWatch(
                            mayRestart: _mayRestart,
                            child: RealmApp.router(
                              title: branding.name,
                              branding: _colored(branding, look.appColor),
                              brightness: look.brightness ?? widget.brightness,
                              finish: .ink,
                              routerConfig: _router,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The picture that the cards bring for Energy.
  ImageProvider? _energyPicture(BuildContext context) =>
      switch (_activeCatalog.energyImageUri) {
        final uri? => NetworkImage(
          uri.toString(),
          headers: CardPictureHeaders.of(context, uri),
        ),
        null => null,
      };

  Widget _withSharing(Widget child) => switch (_sharing) {
    final sharing? => MatchSharingScope(sharing: sharing, child: child),
    null => child,
  };
}

/// [branding] in the [color] that the player likes, if there is one.
AppBranding _colored(AppBranding branding, LookColor? color) => color == null
    ? branding
    : AppBranding(
        name: branding.name,
        primaryColorArgb: color.vivid.toARGB32(),
        tagline: branding.tagline,
        logoUrl: branding.logoUrl,
      );

/// What people play who have no deck of their own. A pack that somebody opened
/// alone may have none for them, and then the table says so.
DeckList _starterDeck(CardCatalog catalog) =>
    catalog.starterDecks.firstOrNull?.deck ?? buildStarterDeck(.red);

class _CorsairShell extends StatelessWidget {
  const _CorsairShell({
    required this.branding,
    required this.location,
    required this.onSelectTab,
    required this.onRejoin,
    required this.onOpenSettings,
    required this.child,
  });

  final AppBranding branding;
  final String location;
  final void Function(CorsairTab tab) onSelectTab;

  /// Goes back into the player's own match that is still going on.
  final void Function(String matchId) onRejoin;
  final void Function(BuildContext context) onOpenSettings;
  final Widget child;

  static final List<RealmDestination> _destinations = [
    for (final tab in CorsairTab.values)
      RealmDestination(
        key: ValueKey('corsair_nav_${tab.key}'),
        identifier: 'corsair_nav_${tab.key}',
        icon: Icon(tab.icon),
        selectedIcon: Icon(tab.selectedIcon),
        label: tab.label,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final activeTab = CorsairTab.fromLocation(location);
    final selectedIndex = CorsairTab.values.indexOf(activeTab);
    final page = Column(
      crossAxisAlignment: .stretch,
      children: [
        const UpdateNotice(confirm: confirmLeavingDeck),
        // The lobby has its own, which scrolls away with the page.
        if (location != CorsairRoutes.lobby)
          BlocSelector<LobbyCubit, LobbyState, ActiveMatchSummaryDto?>(
            selector: (state) => state is LobbyReady ? state.activeMatch : null,
            builder: (_, match) => match == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: ActiveMatchRejoinBanner(
                      activeMatch: match,
                      onRejoin: onRejoin,
                    ),
                  ),
          ),
        Expanded(key: const ValueKey('corsair_shell_page'), child: child),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= corsairMediumBreakpoint;
        return RealmPage(
          key: const ValueKey('corsair_shell_scaffold'),
          topBar: RealmTopBar(
            title: Text(
              branding.name,
              key: const ValueKey('corsair_app_title'),
            ),
            actions: [
              Semantics(
                identifier: 'corsair_settings_button',
                child: RealmIconButton(
                  key: const ValueKey('corsair_settings_button'),
                  tooltip: 'Settings',
                  onPressed: () => onOpenSettings(context),
                  icon: const Icon(RealmIcons.settings),
                ),
              ),
            ],
          ),
          bottomBar: useRail
              ? null
              : RealmNavBar(
                  key: const ValueKey('corsair_nav_bar'),
                  destinations: _destinations,
                  selected: selectedIndex,
                  onSelected: (index) => onSelectTab(CorsairTab.values[index]),
                ),
          child: useRail
              ? Row(
                  crossAxisAlignment: .stretch,
                  children: [
                    RealmNavRail(
                      key: const ValueKey('corsair_nav_rail'),
                      destinations: _destinations,
                      selected: selectedIndex,
                      onSelected: (index) =>
                          onSelectTab(CorsairTab.values[index]),
                    ),
                    Expanded(child: page),
                  ],
                )
              : page,
        );
      },
    );
  }
}

class _LobbyTabView extends StatefulWidget {
  const _LobbyTabView({
    required this.onPlaySolo,
    required this.onPlaySoloWithSetup,
    required this.onPlayGoldfish,
    required this.onContinueSolo,
    required this.onContinueGoldfish,
    required this.onPlayBothSides,
    required this.onContinueBothSides,
    required this.isServerGone,
    required this.onReconnect,
    required this.onOpenMatch,
    required this.onOpenReplay,
    required this.onReviewMatch,
    required this.onOpenResults,
    required this.onOpenDeckBuilder,
    required this.onOpenSignIn,
    required this.soloModes,
  });

  final List<SoloMode> soloModes;
  final void Function({DeckList? deck}) onPlaySolo;
  final void Function({
    required DeckList opponentDeck,
    required BotDifficulty difficulty,
    required BotStyle style,
    DeckList? deck,
  })
  onPlaySoloWithSetup;
  final void Function({DeckList? deck}) onPlayGoldfish;
  final VoidCallback onContinueSolo;
  final VoidCallback onContinueGoldfish;
  final VoidCallback onPlayBothSides;
  final VoidCallback onContinueBothSides;
  final bool Function() isServerGone;
  final Future<void> Function() onReconnect;
  final void Function(String matchId) onOpenMatch;
  final void Function(MatchReplayResponse replay) onOpenReplay;
  final void Function(MatchRecord match) onReviewMatch;
  final VoidCallback onOpenResults;
  final VoidCallback onOpenDeckBuilder;
  final VoidCallback onOpenSignIn;

  @override
  State<_LobbyTabView> createState() => _LobbyTabViewState();
}

class _LobbyTabViewState extends State<_LobbyTabView> {
  bool _hasSolo = false;
  bool _hasGoldfish = false;
  bool _hasBothSides = false;
  bool _hasPlayed = false;

  /// Runs again when the cards change, a table closes, or somebody signs out,
  /// which can all take the kept matches away.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.watch<PlayerAuthCubit>();
    final table = context.watch<TableCubit>();
    _hasSolo = table.canResumeLocalMatch(.soloBot);
    _hasGoldfish = table.canResumeLocalMatch(.goldfish);
    _hasBothSides = table.canResumeLocalMatch(.bothSides);
    _hasPlayed = table.matchLogIds.isNotEmpty;
  }

  Future<void> _reviewMatches() async {
    final match = await showPlayedMatchesDialog(
      context,
      cubit: context.read<TableCubit>(),
    );
    if (match != null && mounted) {
      widget.onReviewMatch(match);
    }
  }

  Future<void> _openSoloSetup(DeckList? deck) async {
    final catalog = context.read<TableCubit>().catalog;
    final decks = switch (context.read<DeckBuilderCubit>().state) {
      DeckBuilderReady(:final decks) => decks,
      DeckBuilderLoading() || DeckBuilderFailure() => const <SavedDeckDto>[],
    };
    final draft = await showSoloSetupDialog(
      context,
      catalog: catalog,
      ownDecks: [for (final saved in decks) _cardsOf(saved)],
    );
    if (draft == null || !mounted) {
      return;
    }
    widget.onPlaySoloWithSetup(
      opponentDeck: draft.opponentDeck,
      difficulty: draft.difficulty,
      style: draft.style,
      deck: deck,
    );
  }

  /// The cards of [saved], or the starter deck that the lobby then promises.
  DeckList _cardsOf(SavedDeckDto? saved) => saved == null
      ? _starterDeck(context.read<TableCubit>().catalog)
      : DeckList(
          name: saved.name,
          leaderId: saved.leaderId,
          mainDeck: saved.mainDeck,
        );

  @override
  Widget build(BuildContext context) {
    final deckState = context.watch<DeckBuilderCubit>().state;
    final authState = context.watch<PlayerAuthCubit>().state;
    final availableDecks = switch (deckState) {
      DeckBuilderReady(:final decks) => decks,
      DeckBuilderLoading() || DeckBuilderFailure() => const <SavedDeckDto>[],
    };
    final catalog = context.watch<TableCubit>().catalog;

    return CorsairLobbyScreen(
      art: (_, card, fallback, alignment) => CorsairCardArt(
        card: card,
        catalog: catalog,
        fallback: fallback,
        alignment: alignment,
      ),
      availableDecks: availableDecks,
      catalog: catalog,
      access: switch (authState) {
        PlayerAuthLoading() => .checking,
        PlayerAuthSignedOut() when widget.isServerGone() => .offline,
        PlayerAuthSignedOut() => .signedOut,
        PlayerAuthSignedIn() => .signedIn,
      },
      onOpenMatch: widget.onOpenMatch,
      onOpenReplay: widget.onOpenReplay,
      onOpenDeckBuilder: widget.onOpenDeckBuilder,
      onOpenSignIn: widget.onOpenSignIn,
      onReconnect: widget.onReconnect,
      onPlaySolo: (deck) => widget.onPlaySolo(deck: _cardsOf(deck)),
      onSoloSetup: (deck) => unawaited(_openSoloSetup(_cardsOf(deck))),
      onPlayGoldfish: (deck) => widget.onPlayGoldfish(deck: _cardsOf(deck)),
      onContinueSolo: _hasSolo ? widget.onContinueSolo : null,
      onContinueGoldfish: _hasGoldfish ? widget.onContinueGoldfish : null,
      onReviewMatches: _hasPlayed ? () => unawaited(_reviewMatches()) : null,
      onOpenResults: _hasPlayed || authState is PlayerAuthSignedIn
          ? widget.onOpenResults
          : null,
      soloModes: [
        ...widget.soloModes,
        if (_hasBothSides)
          SoloMode(
            name: 'continue_both_sides',
            scene: .mirror,
            label: 'Continue Both Sides',
            hint: 'Go on where you left the table.',
            onOpen: widget.onContinueBothSides,
          ),
        SoloMode(
          name: 'both_sides',
          scene: .mirror,
          label: _hasBothSides ? 'New Both Sides' : 'Play Both Sides',
          hint: _hasBothSides
              ? 'A new match replaces the unfinished one.'
              : 'Pick two decks and play against yourself.',
          onOpen: widget.onPlayBothSides,
        ),
      ],
    );
  }
}

class _DecksTabView extends StatelessWidget {
  const _DecksTabView({
    required this.catalog,
    required this.onPlaySolo,
    required this.onSelectForOnline,
    required this.onGetHelp,
    required this.onBuild,
  });

  final CardCatalog catalog;
  final void Function(DeckList deck) onPlaySolo;
  final void Function(SavedDeckDto deck) onSelectForOnline;
  final void Function(DeckList deck, GameFormat? format) onGetHelp;
  final void Function(String? leaderId, GameFormat? format) onBuild;

  @override
  Widget build(BuildContext context) => DeckBuilderScreen(
    key: ValueKey(
      'corsair_decks_${catalog.manifest.packId}_${catalog.manifest.version}',
    ),
    catalog: catalog,
    art: (_, card, fallback, alignment) => CorsairCardArt(
      card: card,
      catalog: catalog,
      fallback: fallback,
      alignment: alignment,
    ),
    onPlaySolo: onPlaySolo,
    onSelectForOnline: onSelectForOnline,
    onGetHelp: onGetHelp,
    onBuild: onBuild,
    onShowMissing: (deck) => unawaited(
      showMissingCardsDialog(context, deck: deck, catalog: catalog),
    ),
  );
}

/// The ways from the catalog to the player's lists and to the statistics.
class _CatalogActions extends StatelessWidget {
  const _CatalogActions({
    required this.onOpenLists,
    required this.onOpenStatistics,
  });

  final VoidCallback onOpenLists;
  final VoidCallback onOpenStatistics;

  @override
  Widget build(BuildContext context) {
    // A phone has no room for a second text beside the name of the pack.
    final isNarrow =
        MediaQuery.sizeOf(context).width <
        720 * MediaQuery.textScalerOf(context).scale(1);
    return Row(
      mainAxisSize: .min,
      spacing: 8,
      children: [
        Semantics(
          identifier: 'corsair_catalog_statistics_button',
          child: isNarrow
              ? RealmIconButton(
                  key: const ValueKey('corsair_catalog_statistics_button'),
                  tooltip: 'Card statistics',
                  onPressed: onOpenStatistics,
                  icon: const Icon(RealmIcons.chartBar),
                )
              : RealmButton.soft(
                  key: const ValueKey('corsair_catalog_statistics_button'),
                  onPressed: onOpenStatistics,
                  icon: const Icon(RealmIcons.chartBar),
                  child: const Text('Statistics'),
                ),
        ),
        Flexible(
          child: Semantics(
            identifier: 'corsair_catalog_lists_button',
            child: RealmButton.soft(
              key: const ValueKey('corsair_catalog_lists_button'),
              onPressed: onOpenLists,
              icon: const Icon(RealmIcons.listChecks),
              child: const Text('My Lists'),
            ),
          ),
        ),
      ],
    );
  }
}

class _AccountTabView extends StatelessWidget {
  const _AccountTabView({
    required this.title,
    required this.onContinueSolo,
    this.inviteCode,
  });

  final String title;
  final VoidCallback onContinueSolo;
  final String? inviteCode;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<PlayerAuthCubit, PlayerAuthState>(
        builder: (context, state) => switch (state) {
          PlayerAuthLoading() => const Center(
            child: RealmSpinner(
              key: ValueKey('corsair_account_loading'),
              semanticsLabel: 'Checking player session',
            ),
          ),
          PlayerAuthSignedIn() => CorsairProfileScreen(
            confirmSignOut: () => confirmLeavingDeck(context),
          ),
          PlayerAuthSignedOut() => CorsairSignInScreen(
            key: ValueKey(inviteCode),
            inviteCode: inviteCode,
            title: title,
            onContinueSolo: onContinueSolo,
          ),
        },
      );
}

sealed class _TableLaunch {
  const _TableLaunch();
}

final class _SoloLaunch extends _TableLaunch {
  const _SoloLaunch({
    this.deck,
    this.opponentDeck,
    this.difficulty = .planning,
    this.style = .balanced,
    this.seed,
    this.resume = false,
  });

  final DeckList? deck;
  final DeckList? opponentDeck;
  final BotDifficulty difficulty;
  final BotStyle style;

  /// Which deal to play, or `null` for a new one.
  final int? seed;

  /// Whether to go on with the match that the device kept, if there is one.
  final bool resume;
}

final class _GoldfishLaunch extends _TableLaunch {
  const _GoldfishLaunch({this.deck, this.seed, this.resume = false});

  final DeckList? deck;

  /// Which deal to play, or `null` for a new one.
  final int? seed;

  /// Whether to go on with the match that the device kept, if there is one.
  final bool resume;
}

final class _BothSidesLaunch extends _TableLaunch {
  const _BothSidesLaunch({this.setup, this.seed});

  /// The decks, or `null` to go on with the match that the device kept.
  final BothSidesSetupDraft? setup;

  /// Which deal to play, or `null` for a new one.
  final int? seed;
}

final class _OnlineMatchLaunch extends _TableLaunch {
  const _OnlineMatchLaunch({required this.matchId});

  final String matchId;
}

final class _ReplayLaunch extends _TableLaunch {
  const _ReplayLaunch({this.replay, this.played});

  final MatchReplayResponse? replay;

  /// A match from this device instead.
  final MatchRecord? played;
}

final class _WatchLaunch extends _TableLaunch {
  const _WatchLaunch(this.setup);

  final WatchSetupDraft setup;
}

class _TableRouteScreen extends StatefulWidget {
  const _TableRouteScreen({
    required this.launch,
    required this.storage,
    required this.resolveDefaultDeck,
    required this.resolvePlayerHandle,
    required this.onBack,
    this.onRematch,
    this.onLeft,
    this.exitLabel,
  });

  /// Runs when the page of an online match is gone, however the player left.
  final VoidCallback? onLeft;

  /// Opens the next match with the same opponent.
  final ValueChanged<String>? onRematch;
  final _TableLaunch launch;
  final AppStorage storage;
  final DeckList Function() resolveDefaultDeck;
  final String Function() resolvePlayerHandle;
  final VoidCallback onBack;

  /// Where [onBack] leads after the match, or `null` for the lobby.
  final String? exitLabel;

  @override
  State<_TableRouteScreen> createState() => _TableRouteScreenState();
}

class _TableRouteScreenState extends State<_TableRouteScreen> {
  /// Where the last match of this page began.
  TableCubit? _table;

  @override
  void initState() {
    super.initState();
    _triggerLaunch(widget.launch);
  }

  /// The browser's way back leaves the table, too. Otherwise the opponent would
  /// see somebody there who is gone, and two bots would play on for nobody.
  @override
  void dispose() {
    if (widget.launch case _OnlineMatchLaunch(:final matchId)) {
      unawaited(_table?.leaveOnlineMatch(matchId));
      widget.onLeft?.call();
    }
    if (widget.launch is _WatchLaunch) {
      // Nobody can hear of it while the page closes.
      scheduleMicrotask(() => _table?.pauseReplay());
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _TableRouteScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_shouldRelaunch(oldWidget.launch, widget.launch)) {
      _triggerLaunch(widget.launch);
    }
  }

  bool _shouldRelaunch(_TableLaunch previous, _TableLaunch next) => switch ((
    previous,
    next,
  )) {
    (
      _SoloLaunch(
        deck: final a,
        opponentDeck: final oppA,
        difficulty: final dA,
        style: final styleA,
        seed: final seedA,
      ),
      _SoloLaunch(
        deck: final b,
        opponentDeck: final oppB,
        difficulty: final dB,
        style: final styleB,
        seed: final seedB,
      ),
    ) =>
      !_sameDeck(a, b) ||
          !_sameDeck(oppA, oppB) ||
          dA != dB ||
          styleA != styleB ||
          seedA != seedB,
    (
      _GoldfishLaunch(deck: final a, seed: final seedA),
      _GoldfishLaunch(deck: final b, seed: final seedB),
    ) =>
      !_sameDeck(a, b) || seedA != seedB,
    (
      _OnlineMatchLaunch(matchId: final a),
      _OnlineMatchLaunch(matchId: final b),
    ) =>
      a != b,
    (
      _ReplayLaunch(replay: final a, played: final playedA),
      _ReplayLaunch(replay: final b, played: final playedB),
    ) =>
      a?.summary.matchId != b?.summary.matchId || playedA?.id != playedB?.id,
    (
      _BothSidesLaunch(setup: final a, seed: final seedA),
      _BothSidesLaunch(setup: final b, seed: final seedB),
    ) =>
      !identical(a, b) || seedA != seedB,
    (_WatchLaunch(setup: final a), _WatchLaunch(setup: final b)) => !identical(
      a,
      b,
    ),
    _ => true,
  };

  static bool _sameDeck(DeckList? a, DeckList? b) {
    if (identical(a, b)) {
      return true;
    }
    if (a == null || b == null) {
      return false;
    }
    if (a.name != b.name ||
        a.leaderId != b.leaderId ||
        a.mainDeck.length != b.mainDeck.length) {
      return false;
    }
    for (var i = 0; i < a.mainDeck.length; i++) {
      if (a.mainDeck[i].cardId != b.mainDeck[i].cardId ||
          a.mainDeck[i].count != b.mainDeck[i].count) {
        return false;
      }
    }
    return true;
  }

  Future<void> _startLocal(
    TableCubit table, {
    required TableMode mode,
    required bool resume,
    required Future<void> Function() start,
  }) async {
    // Asked before, because the answer of the other call comes only after the
    // first frame, which would show a table without a match.
    if (resume && table.canResumeLocalMatch(mode)) {
      await table.resumeLocalMatch(mode);
    } else {
      await start();
    }
  }

  void _triggerLaunch(_TableLaunch launch) {
    final table = _table = context.read<TableCubit>();
    final handle = widget.resolvePlayerHandle();
    switch (launch) {
      case _SoloLaunch(
        :final deck,
        :final opponentDeck,
        :final difficulty,
        :final style,
        :final seed,
        :final resume,
      ):
        unawaited(
          _startLocal(
            table,
            mode: .soloBot,
            resume: resume,
            start: () => table.startSoloBot(
              replacesKept: !resume,
              playerDeck: deck ?? widget.resolveDefaultDeck(),
              botDeck: opponentDeck,
              difficulty: difficulty,
              seed: seed ?? newMatchSeed(),
              playerHandle: handle,
              style: style,
              botHandle: soloBotName(difficulty, style),
            ),
          ),
        );
      case _GoldfishLaunch(:final deck, :final seed, :final resume):
        unawaited(
          _startLocal(
            table,
            mode: .goldfish,
            resume: resume,
            start: () => table.startGoldfish(
              replacesKept: !resume,
              playerDeck: deck ?? widget.resolveDefaultDeck(),
              seed: seed ?? newMatchSeed(),
              playerHandle: handle,
            ),
          ),
        );
      case _BothSidesLaunch(:final setup, :final seed):
        final resume = setup == null && seed == null;
        final first = setup?.first ?? widget.resolveDefaultDeck();
        final second =
            setup?.second ??
            table.catalog.opponentDeck(against: first) ??
            first;
        final (firstName, secondName) = soloSideNames(first, second);
        unawaited(
          _startLocal(
            table,
            mode: .bothSides,
            resume: resume,
            start: () => table.startBothSides(
              replacesKept: !resume,
              firstDeck: first,
              secondDeck: second,
              firstHandle: firstName,
              secondHandle: secondName,
              seed: seed ?? newMatchSeed(),
            ),
          ),
        );
      case _WatchLaunch(:final setup):
        final (first, second) = setup.names;
        unawaited(
          table.watchBots(
            p1: setup.first,
            p2: setup.second,
            p1Handle: first,
            p2Handle: second,
            seed: newMatchSeed(),
          ),
        );
      case _OnlineMatchLaunch(:final matchId):
        if (matchId.trim().isNotEmpty) {
          unawaited(table.joinOnlineMatch(matchId: matchId));
        }
      case _ReplayLaunch(:final replay, :final played):
        if (replay != null) {
          unawaited(
            table.loadReplay(
              record: replay.record,
              p1Handle: replay.summary.p1Handle,
              p2Handle: replay.summary.p2Handle,
              // Players see their own match from their side.
              viewer: handle == replay.summary.p1Handle
                  ? .p1
                  : handle == replay.summary.p2Handle
                  ? .p2
                  : .spectator,
              // People played it, but nobody kept what it looked like.
              looks: const {},
            ),
          );
        } else if (played != null) {
          unawaited(table.loadPlayedMatch(played));
        } else if (table.localReplayRecord != null) {
          unawaited(table.openLocalReplay());
        }
    }
  }

  /// The next match with the same opponent, once it has started.
  String? _rematchOf(TableState state) => switch ((widget.launch, state)) {
    (
      _OnlineMatchLaunch(:final matchId),
      TableActive(:final projectedState, :final rematch?),
    )
        when projectedState.matchId == matchId =>
      rematch.nextMatchId,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => BlocListener<TableCubit, TableState>(
    listenWhen: (before, after) => _rematchOf(before) != _rematchOf(after),
    listener: (_, state) {
      if (_rematchOf(state) case final next?) {
        widget.onRematch?.call(next);
      }
    },
    child: MatchReviewScope(
      child: SharesMatch(
        child: GameTableScreen(
          onBack: widget.onBack,
          exitLabel: widget.exitLabel ?? 'Return to Lobby',
          storage: widget.storage,
          reviewBuilder: buildMatchReview,
          openCoach: openCoach,
          onOpenSettings: (context) => unawaited(
            showSettingsPage(
              context,
              catalog: context.read<TableCubit>().catalog,
            ),
          ),
          cardArtBuilder: (context, card, fallback) => CorsairCardArt(
            card: card,
            tint: CardArtTint.maybeOf(context),
            catalog: context.read<TableCubit>().catalog,
            fallback: fallback,
          ),
        ),
      ),
    ),
  );
}

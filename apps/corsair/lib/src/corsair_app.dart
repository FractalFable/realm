import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_backup/corsair_backup.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_meta/corsair_meta.dart';
import 'package:corsair_music/corsair_music.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_results/corsair_results.dart';
import 'package:corsair_review/corsair_review.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'app_version.dart';
import 'backup_parts.dart';
import 'bot_decks_watch.dart';
import 'card_inspector.dart';
import 'cards.dart';
import 'catalog_actions.dart';
import 'corsair_shell.dart';
import 'decks_tab.dart';
import 'kept_runs.dart';
import 'leader_art.dart';
import 'market_tab.dart';
import 'mode_match.dart';
import 'offline_repositories.dart';
import 'page_exit/ask_before_page_exit.dart'
    if (dart.library.js_interop) 'page_exit/ask_before_page_exit_web.dart';
import 'practice_page.dart';
import 'routes.dart';
import 'settings_page.dart';
import 'shared_match.dart';
import 'sync_parts.dart';
import 'sync_shelves.dart';
import 'sync_views.dart';
import 'table_page.dart';
import 'tabs.dart';
import 'tournament_pages.dart';
import 'updates/app_updates.dart';

export 'corsair_shell.dart' show corsairMediumBreakpoint;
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

part 'app/app_modes.dart';
part 'app/app_routes.dart';
part 'app/app_session.dart';
part 'app/app_sync.dart';
part 'app/app_training.dart';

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

class _CorsairAppState extends _AppSession
    with _AppModes, _AppSync, _AppTraining, _AppRoutes {
  /// The last one that turned out to be no different from [_activeCatalog].
  CardCatalog? _sameCatalog;

  StreamSubscription<DeckBuilderState>? _decksSubscription;
  StreamSubscription<CardListsState>? _ownedSubscription;

  StreamSubscription<CatalogState>? _catalogSubscription;
  StreamSubscription<PlayerAuthState>? _authSubscription;
  StreamSubscription<LobbyState>? _lobbySubscription;
  String? _lastSignedInAccountId;

  /// Another device can have changed the lists while this one was put away.
  late final AppLifecycleListener _lifecycle;

  late final VoidCallback _stopAskingBeforeExit;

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
    _tableCubit = _newTableCubit(_activeCatalog);
    _metaCubit = _newMetaCubit(_deckBuilderCubit);
    _deckHelperCubit = _newDeckHelperCubit(_deckBuilderCubit);
    _learningCubit = _newLearningCubit(_activeCatalog);
    _voyageCubit = _newVoyageCubit(_activeCatalog);
    _arenaCubit = _newArenaCubit(_activeCatalog);
    _botTournamentCubit = _newBotTournamentCubit(_activeCatalog);
    _onlineArenaCubit = _newOnlineArenaCubit(_activeCatalog);
    _tournamentsCubit = TournamentsCubit(
      deps.tournamentRepository ?? FakeTournamentRepository(),
      onGameStarted: _openMatch,
      reconnect: _authCubit.bootstrap,
    );

    unawaited(_music?.start());
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_cardListsCubit.refresh());
        _syncNow();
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
    _openSync();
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
        !_tournamentsCubit.isPlaying &&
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

  TableCubit _newTableCubit(CardCatalog catalog) {
    final deps = widget.dependencies;
    return TableCubit(
      catalog: catalog,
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
  }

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
    _closeSync();
    _router.dispose();
    _sharing?.dispose();
    _sounds.dispose();
    _music?.dispose();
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
    unawaited(_marketCubit.close());
    unawaited(_learningCubit.close());
    unawaited(_voyageCubit.close());
    unawaited(_arenaCubit.close());
    unawaited(_botTournamentCubit.close());
    unawaited(_onlineArenaCubit.close());
    unawaited(_tournamentsCubit.close());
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
    final oldBotTournament = _botTournamentCubit;
    final oldOnlineArena = _onlineArenaCubit;
    final deps = widget.dependencies;
    final nextCatalog = state.catalog;
    final nextDecks = DeckBuilderCubit(
      repository: deps.deckRepository,
      catalog: nextCatalog,
      openDeck: oldDecks.openDeck,
    );
    setState(() {
      _activeCatalog = nextCatalog;
      _sameCatalog = null;
      _deckBuilderCubit = nextDecks;
      _tableCubit = _newTableCubit(nextCatalog);
      _metaCubit = _newMetaCubit(nextDecks);
      _deckHelperCubit = _newDeckHelperCubit(nextDecks);
      _learningCubit = _newLearningCubit(nextCatalog);
      _voyageCubit = _newVoyageCubit(nextCatalog);
      _arenaCubit = _newArenaCubit(nextCatalog);
      _botTournamentCubit = _newBotTournamentCubit(nextCatalog);
      _onlineArenaCubit = _newOnlineArenaCubit(
        nextCatalog,
        wasWaiting: oldOnlineArena.isWaiting,
      );
    });
    _openPartsOf(nextCatalog);
    _syncNow();
    unawaited(oldDecks.close());
    unawaited(oldTable.close());
    unawaited(oldMeta.close());
    unawaited(oldHelper.close());
    unawaited(oldLearning.close());
    unawaited(oldVoyage.close());
    unawaited(oldArena.close());
    unawaited(oldBotTournament.close());
    unawaited(oldOnlineArena.close());
    unawaited(nextDecks.load());
    if (_authCubit.state is! PlayerAuthLoading) {
      unawaited(_onlineArenaCubit.load());
    }
  }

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
      if (state is! PlayerAuthLoading &&
          _tournamentsCubit.state is! TournamentsReady) {
        unawaited(_tournamentsCubit.load());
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
    unawaited(_tournamentsCubit.load());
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
          BlocProvider<BotTournamentCubit>.value(value: _botTournamentCubit),
          BlocProvider<OnlineArenaCubit>.value(value: _onlineArenaCubit),
          BlocProvider<TournamentsCubit>.value(value: _tournamentsCubit),
        ],
        child: BotDecksWatch(
          store: BotDeckStore(_modeStorage),
          catalog: _activeCatalog,
          child: _withSync(
            _withSharing(
              SoundScope(
                sounds: _sounds,
                child: MusicScope(
                  player: _music,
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
                            actionsFor: (card) =>
                                CardPictureActions(card: card),
                            child: StandardColor(
                              color: Color(branding.primaryColorArgb),
                              child: EnergyPictureScope(
                                picture: _energyPicture(context),
                                child: UpdateWatch(
                                  mayRestart: _mayRestart,
                                  child: CardInspectorScope(
                                    inspector: AppCardInspector(_activeCatalog),
                                    child: RealmApp.router(
                                      title: branding.name,
                                      branding: _colored(
                                        branding,
                                        look.appColor,
                                      ),
                                      brightness:
                                          look.brightness ?? widget.brightness,
                                      finish: .ink,
                                      routerConfig: _router,
                                    ),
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

part of '../corsair_app.dart';

/// What each address shows, and what its pages ask of the app.
mixin _AppRoutes on _AppSession, _AppModes, _AppSync, _AppTraining {
  @override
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
        builder: (context, state, child) => CorsairShell(
          branding: _branding,
          words: _activeCatalog.words,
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
            builder: (context, _) => _withOthers(
              [
                for (final mode in TableMode.values)
                  if (mode.isLocal) .matches(_modeStorage, mode),
              ],
              (_) => LobbyTab(
                storage: _modeStorage,
                onPlaySolo: _openSoloPlay,
                onPlaySoloWithSetup: _openSoloPlay,
                onPlayGoldfish: _openGoldfishPlay,
                // Without a deck, these go on with the match that was kept.
                onContinueSolo: () => _router.go(CorsairRoutes.playSolo),
                onContinueGoldfish: () =>
                    _router.go(CorsairRoutes.playGoldfish),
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
                onTrain: () => _router.go(CorsairRoutes.training),
                onOpenTournaments: () => _router.go(CorsairRoutes.tournaments),
                onOpenDeckBuilder: () => _router.go(CorsairRoutes.decks),
                onOpenSignIn: () => _router.go(CorsairRoutes.auth),
                soloModes: _soloModes,
              ),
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
                        art: leaderArtOf(_activeCatalog),
                        onBack: () => _router.go(CorsairRoutes.lobby),
                        onTrain: () => _router.go(CorsairRoutes.training),
                      ),
                    ),
                  ),
                ),
          ),
          GoRoute(
            path: CorsairRoutes.training,
            builder: (context, _) => _trainingPage(context),
          ),
          GoRoute(
            path: CorsairRoutes.learn,
            builder: (context, _) => _withOthers(
              const [],
              (_) => LearningScreen(
                catalog: _activeCatalog,
                cardBuilder: (card) => ModeCard(card, catalog: _activeCatalog),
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
          ),
          GoRoute(
            path: CorsairRoutes.voyage,
            builder: (_, _) => _withOthers(
              [.voyage(_modeStorage)],
              (_) => VoyageScreen(
                cardBuilder: (card) =>
                    VoyageCard(card, catalog: _activeCatalog),
                smallCardBuilder: (card) =>
                    CardThumbnail(card, catalog: _activeCatalog),
                unfinishedFight: unfinishedModeMatch(
                  _modeStorage,
                  voyageSlot,
                  // The cards of the fight, among them the upgraded ones.
                  catalog: _voyageCubit.fight?.catalog ?? _activeCatalog,
                ),
                onFight: _openFight,
              ),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.arena,
            builder: (context, _) => _withOthers(
              [.arena(_modeStorage)],
              (_) => CardArtScope(
                builder: _smallCardArt,
                child: CardPreviewHost(
                  child: ArenaScreen(
                    cardBuilder: (card) =>
                        ModeCard(card, catalog: _activeCatalog, isLarge: true),
                    smallCardBuilder: (card) =>
                        SmallCard(card, catalog: _activeCatalog),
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
          ),
          GoRoute(
            path: CorsairRoutes.arenaOnline,
            builder: (context, _) => CardArtScope(
              builder: _smallCardArt,
              child: CardPreviewHost(
                child: OnlineArenaScreen(
                  // Another one when the cards change.
                  key: ObjectKey(_onlineArenaCubit),
                  cardBuilder: (card) =>
                      ModeCard(card, catalog: _activeCatalog, isLarge: true),
                  smallCardBuilder: (card) =>
                      SmallCard(card, catalog: _activeCatalog),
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
            path: CorsairRoutes.tournaments,
            builder: (_, _) => const TournamentsPage(),
          ),
          // Before the next one, which would take it for an ID.
          GoRoute(
            path: CorsairRoutes.botTournament,
            builder: (_, _) => _withOthers(
              [.botTournament(_modeStorage)],
              (_) => BotTournamentPage(
                playerName: _resolvePlayerHandle(),
                unfinishedGame: unfinishedModeMatch(
                  _modeStorage,
                  botTournamentSlot,
                  catalog: _activeCatalog,
                ),
                onPlay: _openTournamentGame,
              ),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.tournamentPattern,
            builder: (_, state) {
              final id = state.pathParameters['tournamentId'] ?? '';
              return TournamentPage(key: ValueKey(id), id: id);
            },
          ),
          GoRoute(
            path: CorsairRoutes.decks,
            builder: (context, _) => DecksTab(
              catalog: _activeCatalog,
              prints: _cardPrints,
              files: _cardPictures.files,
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
              headerAction: CatalogActions(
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
              onCompareOrders: () => _router.go(CorsairRoutes.market),
            ),
          ),
          GoRoute(
            path: CorsairRoutes.market,
            builder: (_, _) => BlocProvider.value(
              value: _marketCubit,
              child: MarketTab(
                catalog: _activeCatalog,
                files: _cardPictures.files,
                onBack: () => _router.go(CorsairRoutes.cardLists),
              ),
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
            builder: (_, _) => AccountTab(
              title: _branding.name,
              onContinueSolo: _openSoloPlay,
            ),
          ),
          GoRoute(
            path: CorsairRoutes.invitePattern,
            builder: (_, state) => AccountTab(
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
            builder: (_, _) => AccountTab(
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
            final SoloMatchLaunchArgs args => SoloLaunch(
              deck: args.playerDeck,
              opponentDeck: args.opponentDeck,
              difficulty: args.difficulty,
              style: args.style,
              seed: seed,
            ),
            final DeckList deck => SoloLaunch(deck: deck, seed: seed),
            _ => SoloLaunch(resume: seed == null, seed: seed),
          };
          return TablePage(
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
            _withNotice(ModeMatchPage(open: () => _learningTable(state.extra))),
      ),
      GoRoute(
        path: CorsairRoutes.voyageFight,
        redirect: (_, _) =>
            _voyageCubit.fight == null ? CorsairRoutes.voyage : null,
        builder: (_, state) =>
            _withNotice(ModeMatchPage(open: () => _voyageTable(state.extra))),
      ),
      GoRoute(
        path: CorsairRoutes.arenaMatch,
        redirect: (_, _) =>
            _arenaCubit.match == null ? CorsairRoutes.arena : null,
        builder: (_, state) =>
            _withNotice(ModeMatchPage(open: () => _arenaTable(state.extra))),
      ),
      GoRoute(
        path: CorsairRoutes.botTournamentGame,
        redirect: (_, _) => _botTournamentCubit.myGame == null
            ? CorsairRoutes.botTournament
            : null,
        builder: (_, state) => _withNotice(
          ModeMatchPage(open: () => _tournamentTable(state.extra)),
        ),
      ),
      GoRoute(
        path: CorsairRoutes.playGoldfish,
        builder: (_, state) => TablePage(
          launch: switch (state.extra) {
            final DeckList deck => GoldfishLaunch(
              deck: deck,
              seed: _seedOf(state),
            ),
            _ => GoldfishLaunch(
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
        builder: (_, state) => TablePage(
          launch: BothSidesLaunch(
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
        builder: (_, state) => TablePage(
          launch: WatchLaunch(state.extra! as WatchSetupDraft),
          resolveDefaultDeck: _resolveActiveDeck,
          resolvePlayerHandle: _resolvePlayerHandle,
          storage: _modeStorage,
          onBack: _exitTable,
        ),
      ),
      GoRoute(
        path: CorsairRoutes.trainingMoment,
        // Nobody knows which one it was after a reload.
        redirect: (_, state) =>
            state.extra is Practice ? null : CorsairRoutes.training,
        builder: (context, state) =>
            _practicePage(context, state.extra! as Practice),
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
          // After a reload, the arena and the tournament are heard of only later.
          final isArena = context.select<OnlineArenaCubit, bool>(
            (cubit) => cubit.hasMatch(matchId),
          );
          final tournament = context.select<TournamentsCubit, String?>(
            (cubit) => cubit.tournamentOf(matchId),
          );
          return TablePage(
            launch: OnlineMatchLaunch(matchId: matchId),
            resolveDefaultDeck: _resolveActiveDeck,
            resolvePlayerHandle: _resolvePlayerHandle,
            storage: _modeStorage,
            onBack: () => _exitTable(
              to: tournament != null
                  ? CorsairRoutes.tournament(tournament)
                  : isArena
                  ? CorsairRoutes.arenaOnline
                  : null,
            ),
            onLeft: () => unawaited(_lobbyCubit.refreshActiveMatch()),
            exitLabel: tournament != null
                ? 'Return to Tournament'
                : isArena
                ? 'Return to Arena'
                : null,
            // Instead of the match that is over, so that the browser's way
            // back does not lead there and forward again.
            onRematch: (matchId) => Router.neglect(
              context,
              () => _router.go(CorsairRoutes.match(matchId)),
            ),
          );
        },
      ),
      GoRoute(
        path: CorsairRoutes.replay,
        builder: (_, state) => TablePage(
          launch: ReplayLaunch(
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

  Widget _smallCardArt(
    BuildContext context,
    CardDefinition card,
    Widget fallback,
  ) => CorsairCardArt(card: card, catalog: _activeCatalog, fallback: fallback);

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
    _botTournamentCubit.refresh();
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

  Widget _withNotice(Widget table) => TableWithTournamentNotice(child: table);

  void _exitTable({String? to}) => _leaveTable(to ?? CorsairRoutes.lobby);
}

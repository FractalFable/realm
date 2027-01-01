part of '../corsair_app.dart';

/// The ways to play alone: the learning path, voyages, the arena, tournaments
/// against bots, two bots, and both sides.
mixin _AppModes on _AppSession {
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

  BotTournamentCubit _newBotTournamentCubit(CardCatalog catalog) =>
      BotTournamentCubit(
        catalog: catalog,
        store: BotTournamentStore(_modeStorage),
        // The bot at the table needs some of this device, too.
        openPlayer:
            widget.dependencies.openPairs ??
            (catalog) => openPairPlayer(catalog, most: 3),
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
      art: leaderArtOf(_activeCatalog),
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
      art: leaderArtOf(_activeCatalog),
    );
    if (draft != null && mounted) {
      _router.go(CorsairRoutes.playBothSides, extra: draft);
    }
  }

  List<SoloMode> get _soloModes => [
    if (_voyageCubit.state is! VoyageUnavailable)
      SoloMode(
        name: 'voyage',
        scene: .voyage,
        label: 'Voyage',
        hint: 'Cross three seas, or sail until you lose, with a deck that breaks all the rules.',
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
    if (_botTournamentCubit.canStart)
      SoloMode(
        name: 'bot_tournament',
        scene: .summit,
        label: 'Bot Tournament',
        hint: 'Play a whole tournament with your deck against up to 31 bots.',
        onOpen: () => _router.go(CorsairRoutes.botTournament),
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

  void _openTournamentGame(BotTournamentGame game) {
    // Another tab can have been faster. Then the screen shows that now.
    _botTournamentCubit.refresh();
    if (_botTournamentCubit.myGame?.id == game.id) {
      _router.go(CorsairRoutes.botTournamentGame, extra: game);
    }
  }

  /// The table for the game that the tournament screen opened, which is [extra].
  /// See [_learningTable].
  ModeMatchScreen _tournamentTable(Object? extra) {
    final cubit = _botTournamentCubit;
    final open = cubit.myGame!;
    final run = cubit.state.run!;
    final opponent = run.entrants[open.p2];
    return ModeMatchScreen(
      openBotThinker: widget.dependencies.openBot,
      storage: _modeStorage,
      playerHandle: _resolvePlayerHandle(),
      onlyContinues: extra is! BotTournamentGame || extra.id != open.id,
      match: ModeMatch(
        name: open.id,
        slot: botTournamentSlot,
        mode: .solo,
        appCatalog: _activeCatalog,
        catalog: cubit.catalog,
        deck: run.entrants[open.p1].deck,
        opponentDeck: opponent.deck,
        opponentName: opponent.name,
        difficulty: run.difficulty,
        terms: .standard,
        seed: open.seed,
      ),
      onEnded: (_, {required won}) {
        cubit.gameEnded(open.id, hasWon: won);
        if (cubit != _botTournamentCubit) {
          // Other cards came during the game. Look again at what is kept.
          _botTournamentCubit.refresh();
        }
      },
      onLeave: () => _router.go(CorsairRoutes.botTournament),
      leaveLabel: 'Return to Tournament',
    );
  }
}

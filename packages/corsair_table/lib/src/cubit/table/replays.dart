part of '../table_cubit.dart';

/// Replays, watched matches of bots, and playing on from a step of them.
mixin _Replays on _TableSession, _MatchLogs, _BotTurns, _LocalMatches {
  /// Builds a deterministic [ReplayRecord] for the current local solo or
  /// goldfish match with its checkpoints, or returns `null` when no local match
  /// is loaded.
  ReplayRecord? buildLocalReplay() => switch ((localReplayRecord, _logger)) {
    (final record?, final logger?) => logger.logOf(record).replay,
    (final record, _) => record,
  };

  /// The checkpoints of the replay that is open, in order.
  List<Checkpoint> replayCheckpoints() {
    final table = state;
    if (table is! TableActive ||
        table.mode != .replay ||
        table.replayRecord == null) {
      return const [];
    }
    final record = table.replayRecord!;
    return [
      for (final step in record.checkpoints)
        if (replayToStep(_catalog, record, step).valueOrNull case final at?)
          Checkpoint(
            start: _MatchLogs._upTo(record, step),
            replayStep: step,
            turn: at.turnNumber,
            viewer: table.projectedState.viewer,
            p1Life: at.p1.life.length,
            p2Life: at.p2.life.length,
          ),
    ];
  }

  /// Opens the current local match's deterministic replay in replay mode.
  Future<void> openLocalReplay({
    ViewerRole viewer = .p1,
    int initialStep = 0,
  }) async {
    final record = buildLocalReplay();
    if (record == null) {
      return;
    }
    await _openReplay(
      _localReplay(record),
      viewer: viewer,
      initialStep: initialStep,
      checkpoints: _checkpoints,
    );
  }

  /// The replay of the local match, which has [record].
  OpenReplay _localReplay(ReplayRecord record) => (
    record: record,
    p1Handle: _localP1Handle,
    p2Handle: _localP2Handle,
    mode: switch (state) {
      TableActive(mode: final mode && (.goldfish || .bothSides)) => mode,
      _ => .soloBot,
    },
    difficulty: _localMode == .bothSides ? null : _bot.difficulty,
    style: _bot.style,
    bots: null,
    own: _localMode == .bothSides ? null : _localSeat,
    looks: null,
    lookPictures: const {},
  );

  /// Whether [playFromHere] works at the step of the replay that is shown.
  bool get canPlayFromHere => switch (_replayGameState) {
    final shown? => _replay != null && !shown.isGameOver,
    null => false,
  };

  /// Whether the opponent only passed in the match of the replay, and does so
  /// again after [playFromHere].
  bool get replayIsGoldfish => _replay?.mode == .goldfish;

  /// Leaves the replay at the step that is shown, and lets the player go on from
  /// there: with [bothSides], or as the one at the bottom of the table against
  /// the bot. Without a choice, it is as in the match.
  ///
  /// The decks stay in the order they were in. This is a try: the device keeps
  /// neither the match nor its log, so it counts nowhere, and an unfinished
  /// match that the device keeps stays there. See [tryAgain] and
  /// [backToReplay].
  void playFromHere({bool? bothSides}) {
    final shown = state;
    final replay = _replay;
    if (shown is TableActive &&
        shown.mode == .replay &&
        replay != null &&
        canPlayFromHere) {
      final step = shown.replayStep ?? 0;
      _try(replay, (
        start: _MatchLogs._upTo(replay.record, step),
        step: step,
        viewer: shown.projectedState.viewer,
        mode: switch (bothSides) {
          null => replay.mode,
          true => .bothSides,
          false => replay.mode == .goldfish ? .goldfish : .soloBot,
        },
      ));
    }
  }

  /// Lets the player try something else from [checkpoint] on, see
  /// [canGoBackToCheckpoint], with the same opponent as now. The match that
  /// counts keeps its result.
  void backToCheckpoint(Checkpoint checkpoint) {
    final record = localReplayRecord;
    final mode = _localMode;
    if (!canGoBackToCheckpoint || record == null || mode == null) {
      return;
    }
    _try(_replay ?? _localReplay(record), (
      start: checkpoint.start,
      step: checkpoint.replayStep,
      viewer: checkpoint.viewer,
      mode: mode,
    ));
  }

  /// Begins the try of [playFromHere] or `backToCheckpoint` again.
  void tryAgain() {
    if ((_replay, _tried) case (final replay?, final tried?)) {
      _try(replay, tried);
    }
  }

  /// Goes back from a try to the step of the replay where it left the match.
  Future<void> backToReplay() async {
    if ((_replay, _tried) case (final replay?, final tried?)) {
      await _openReplay(
        replay,
        viewer: tried.viewer,
        initialStep: tried.step,
        openHands: _openHands && tried.viewer == .spectator,
        checkpoints: _checkpoints,
        flags: _replayFlags,
      );
    }
  }

  void _try(
    OpenReplay replay,
    ({ReplayRecord start, int step, ViewerRole viewer, TableMode mode}) tried,
  ) {
    final ReplayRecord(:p1Deck, :p2Deck, :seed, :terms, :actions) = tried.start;
    final from = replayToStep(
      _catalog,
      tried.start,
      actions.length,
    ).valueOrNull;
    if (from == null || from.isGameOver) {
      return;
    }
    final checkpoints = _checkpoints;
    final openHands = _openHands;
    final flags = _replayFlags;
    _stopSessionTimers();
    _clearLocalMatch();
    _openHands = openHands;
    _checkpoints = checkpoints;
    _replayFlags = flags;
    _replay = replay;
    _tried = tried;
    _localSeat = tried.viewer.seat ?? .p1;
    _localActions.addAll(actions);
    final bot = _localSeat == .p1 ? replay.bots?.p2 : replay.bots?.p1;
    _bot = SoloBot(
      _catalog,
      difficulty: bot?.difficulty ?? replay.difficulty ?? .planning,
      style: bot?.style ?? replay.style,
    );
    var (p1Handle, p2Handle) = (replay.p1Handle, replay.p2Handle);
    if (tried.mode == .bothSides) {
      if (replay.mode == .goldfish || replay.difficulty != null) {
        // The player is "You" there, and the other side the bot.
        (p1Handle, p2Handle) = soloSideNames(p1Deck, p2Deck);
      }
    } else if (replay.difficulty == null && replay.mode != .goldfish) {
      // The bot takes the place of a person, or it is one of two.
      _localSeat == .p1 ? p2Handle += ' (Bot)' : p1Handle += ' (Bot)';
    } else if (_localSeat == .p2) {
      // The player and the bot change places.
      (p1Handle, p2Handle) = (p2Handle, p1Handle);
    }
    _enterLocalMatch(
      from,
      mode: tried.mode,
      p1Deck: p1Deck,
      p2Deck: p2Deck,
      seed: seed,
      p1Handle: p1Handle,
      p2Handle: p2Handle,
      terms: terms,
    );
  }

  /// Loads a deterministic [ReplayRecord] at [initialStep] from [viewer]'s
  /// perspective.
  ///
  /// For [playFromHere], [difficulty] and [style] are those of the bot in this
  /// match, without a difficulty if people played it, and [isGoldfish] says that
  /// the opponent only passed. With [hadBothSides], one player had both, and
  /// otherwise the player had [ownSeat], or that of [viewer]. The [checkpoints] are still there after a try
  /// from this replay. The [looks] and [lookPictures] are
  /// those of [TableActive].
  Future<void> loadReplay({
    required ReplayRecord record,
    String p1Handle = 'Player 1',
    String p2Handle = 'Player 2',
    ViewerRole viewer = .spectator,
    int initialStep = 0,
    BotDifficulty? difficulty,
    BotStyle style = .balanced,
    bool isGoldfish = false,
    bool hadBothSides = false,
    PlayerSeat? ownSeat,
    List<Checkpoint> checkpoints = const [],
    Map<PlayerSeat, MatchLook>? looks,
    Map<String, Uint8List> lookPictures = const {},
  }) => _openReplay(
    (
      record: record,
      p1Handle: p1Handle,
      p2Handle: p2Handle,
      mode: hadBothSides
          ? .bothSides
          : isGoldfish
          ? .goldfish
          : .soloBot,
      difficulty: difficulty,
      style: style,
      bots: null,
      own: hadBothSides ? null : ownSeat ?? viewer.seat,
      looks: looks,
      lookPictures: lookPictures,
    ),
    viewer: viewer,
    initialStep: initialStep,
    checkpoints: checkpoints,
  );

  /// Opens the replay of a match that was [played] on a device, as it has it in
  /// its private log. That of a try does not say who played there
  /// ([MatchRecord.tryMode]), so it opens like a match against a bot.
  Future<void> loadPlayedMatch(MatchRecord played, {int step = 0}) =>
      loadReplay(
        record: played.replay,
        initialStep: step,
        p1Handle: played.p1Handle,
        p2Handle: played.p2Handle,
        viewer: .p1,
        // In a try, the player can have had the other side.
        ownSeat: played.p2Handle == namelessPlayer ? .p2 : .p1,
        hadBothSides: played.mode == TableMode.bothSides.name,
        isGoldfish: played.mode == TableMode.goldfish.name,
        difficulty: BotDifficulty.values
            .where((level) => level.name == played.difficulty)
            .firstOrNull,
        style:
            BotStyle.values
                .where((style) => style.name == played.style)
                .firstOrNull ??
            .balanced,
      );

  /// Opens the match that was [played] at [step], and lets the player go on from
  /// there against the same bot. See [playFromHere].
  // realm-allow-unused: training at the table uses it, in the next PR.
  Future<void> tryPlayedMatch(MatchRecord played, int step) async {
    await loadPlayedMatch(played, step: step);
    // Another match can have begun while a connection closed.
    if (identical(_replay?.record.p1Deck, played.record.p1Deck)) playFromHere();
  }

  /// Lets two bots play each other, for somebody who only watches.
  ///
  /// This is a replay that grows: it begins to play at once, and each step after
  /// the last one is the next move of a bot, until the match is over
  /// ([TableActive.replayGoesOn]). Everything that works on a replay works here,
  /// also going back. The same [seed] and bots give the same match. The device
  /// keeps nothing of it.
  Future<void> watchBots({
    required BotPlayer p1,
    required BotPlayer p2,
    required String p1Handle,
    required String p2Handle,
    int seed = 42,
  }) async {
    final record = ReplayRecord(
      matchId: 'watch_$seed',
      packVersion: _catalog.manifest.version,
      seed: seed,
      p1Deck: p1.deck,
      p2Deck: p2.deck,
      actions: const [],
    );
    await _openReplay(
      (
        record: record,
        p1Handle: p1Handle,
        p2Handle: p2Handle,
        mode: .soloBot,
        difficulty: null,
        style: .balanced,
        bots: (p1: p1, p2: p2),
        own: null,
        looks: null,
        lookPictures: const {},
      ),
      viewer: .spectator,
      openHands: true,
    );
    // Something else can have begun while a connection closed.
    if (state case TableActive(:final replayRecord)
        when identical(replayRecord, record)) {
      toggleReplayAutoPlay();
    }
  }

  Future<void> _openReplay(
    OpenReplay replay, {
    required ViewerRole viewer,
    int initialStep = 0,
    bool openHands = false,
    List<Checkpoint> checkpoints = const [],
    ReplayFlags? flags,
  }) async {
    _stopSessionTimers();
    final generation = _reconnectGeneration;
    if (_isConnected) await _disconnectOnline();
    // Another match can have begun while the connection closed.
    if (generation != _reconnectGeneration || isClosed) return;
    _closeBotThinker();
    _clearLocalMatch();
    _checkpoints = checkpoints;
    final record = replay.record;
    final total = record.actions.length;
    final clamped = initialStep.clamp(0, total);
    switch (replayToStep(_catalog, record, clamped)) {
      case EngineOk(:final value):
        _replayGameState = value;
        _replay = replay;
        _replayFlags = flags ?? _flagStore?.load(record) ?? .none;
        _replaySpeed = ReplaySpeed();
        _openHands = openHands;
        if (replay.bots case (:final p1, :final p2)) {
          SoloBot bot(BotPlayer player) => SoloBot(
            _catalog,
            difficulty: player.difficulty,
            style: player.style,
          );
          _watched = (
            p1: bot(p1),
            p2: bot(p2),
            head: clamped == total
                ? value
                : replayToStep(_catalog, record, total).valueOrNull ?? value,
          );
        }
        emit(
          TableActive(
            mode: .replay,
            projectedState: _projectReplay(value, viewer),
            p1Handle: replay.p1Handle,
            p2Handle: replay.p2Handle,
            replayStep: clamped,
            replayTotalSteps: total,
            replayRecord: record,
            replayFlags: _replayFlags ?? .none,
            replaySpeed: _replaySpeed.at(_replayFlags, clamped, 1),
            replayOwnSeat: replay.own,
            looks: replay.looks,
            lookPictures: replay.lookPictures,
            replayGoesOn: !(_watched?.head.isGameOver ?? true),
          ),
        );
      case EngineErr(:final error):
        emit(TableError('Failed to load replay: ${error.message}'));
    }
  }

  /// Whether the replay is a match between two bots, see [watchBots].
  bool get isWatchingBots => _replay?.bots != null && _tried == null;

  ProjectedGameState _projectReplay(GameState state, ViewerRole viewer) =>
      projectGameState(state, viewer, openHands: _openHands);

  /// Lets the bots go on in [table] until [isEnough] or the match is over.
  /// Returns the table with the longer replay, still at the step it showed.
  TableActive _playOn(
    TableActive table,
    bool Function(GameState head) isEnough,
  ) {
    var (:p1, :p2, :head) = _watched!;
    final record = table.replayRecord!;
    final actions = [...record.actions];
    String? problem;
    try {
      do {
        // As in a simulation, a match that never ends is stopped.
        if (actions.length >= maxSimulatedActions) {
          problem = 'The bots found no end, so the match stops here.';
          break;
        }
        final seat =
            head.pendingPrompt?.player ??
            head.battle?.defenderSeat ??
            head.activePlayer;
        final action = (seat == .p1 ? p1 : p2).chooseAction(head, seat);
        switch (_engine.applyAction(head, seat, action)) {
          case EngineOk(:final value):
            head = value;
          case EngineErr(:final error):
            throw StateError('Bot move refused: ${error.message}');
        }
        actions.add(
          ReplayActionEntry(seq: head.sequence, actor: seat, action: action),
        );
        _replayTurns?.add(head.turnNumber);
      } while (!head.isGameOver && !isEnough(head));
      // A mistake in a card or in the bot is no reason to lose the match.
    } on Object catch (error, trace) {
      addError(error, trace);
      problem = 'The match cannot go on because of a mistake in the app.';
    }
    final longer = ReplayRecord(
      matchId: record.matchId,
      packVersion: record.packVersion,
      seed: record.seed,
      p1Deck: record.p1Deck,
      p2Deck: record.p2Deck,
      actions: actions,
      terms: record.terms,
    );
    _watched = (p1: p1, p2: p2, head: head);
    if (_replay case final replay?) {
      _replay = (
        record: longer,
        p1Handle: replay.p1Handle,
        p2Handle: replay.p2Handle,
        mode: replay.mode,
        difficulty: replay.difficulty,
        style: replay.style,
        bots: replay.bots,
        own: replay.own,
        looks: replay.looks,
        lookPictures: replay.lookPictures,
      );
    }
    return table.copyWith(
      replayRecord: longer,
      replayTotalSteps: actions.length,
      replayGoesOn: problem == null && !head.isGameOver,
      errorBanner: problem,
      clearErrorBanner: problem == null,
    );
  }

  /// Goes to the beginning of the next turn, or with [isBack] to that of this
  /// turn, and from there to the one before. Pauses auto-play. What comes before
  /// the first turn counts as one.
  void stepReplayTurn({bool isBack = false}) {
    final current = state;
    if (current is! TableActive ||
        current.mode != .replay ||
        current.replayRecord == null) {
      return;
    }
    final step = current.replayStep ?? 0;
    final turns = _replayTurns ??= turnsOf(_catalog, current.replayRecord!);
    if (isBack) {
      if (step > 0) seekReplay(turns.indexOf(turns[step - 1]));
      return;
    }
    final turn = turns[step];
    final next = turns.indexWhere((t) => t > turn, step);
    if (next >= 0) {
      seekReplay(next);
    } else if (current.replayGoesOn) {
      final longer = _playOn(current, (head) => head.turnNumber > turn);
      _applyReplaySeek(
        longer.replayTotalSteps!,
        stopAutoPlay: true,
        from: longer,
      );
    } else {
      seekReplay(current.replayTotalSteps ?? 0);
    }
  }

  /// Advances or rewinds an active replay by [delta] steps, pausing auto-play.
  /// While two bots still play, one step after the last is their next move.
  void stepReplay(int delta) {
    final current = state;
    if (current is! TableActive || current.mode != .replay) {
      return;
    }
    final step = current.replayStep ?? 0;
    _applyReplaySeek(step + delta, stopAutoPlay: true);
  }

  /// Seeks an active replay to [step] (clamped to `0..replayTotalSteps`) and
  /// pauses auto-play.
  void seekReplay(int step) {
    if (state case TableActive(:final replayTotalSteps?)) {
      _applyReplaySeek(step.clamp(0, replayTotalSteps), stopAutoPlay: true);
    }
  }

  /// Toggles replay auto-play. Restarts from step `0` when invoked at the end
  /// of a non-empty replay that is over.
  void toggleReplayAutoPlay() {
    final current = state;
    if (current is! TableActive || current.mode != .replay) {
      return;
    }
    final total = current.replayTotalSteps ?? 0;
    if (total == 0 && !current.replayGoesOn) {
      return;
    }
    if (current.replayPlaying) {
      pauseReplay();
      return;
    }
    final step = current.replayStep ?? 0;
    if (step >= total &&
        !current.replayGoesOn &&
        !_applyReplaySeek(0, stopAutoPlay: false)) {
      return;
    }
    final latest = state;
    if (latest is! TableActive || latest.mode != .replay) {
      return;
    }
    emit(latest.copyWith(replayPlaying: true, clearErrorBanner: true));
    _scheduleReplayTick(latest.replaySpeed);
  }

  /// Pauses replay auto-play and cancels any active playback timer.
  void pauseReplay() {
    _stopReplayTimer();
    if (isClosed) return;
    final current = state;
    if (current is TableActive && current.replayPlaying) {
      emit(current.copyWith(replayPlaying: false));
    }
  }

  /// Plays a replay at the next of [ReplayFlag.speeds].
  void toggleReplaySpeed() {
    final current = state;
    if (current is! TableActive || current.mode != .replay) {
      return;
    }
    final nextSpeed = _replaySpeed.next(current.replaySpeed);
    emit(current.copyWith(replaySpeed: nextSpeed));
    // A flag holds the replay for as long at each speed.
    if (current.replayPlaying && !_isHeldByFlag) {
      _scheduleReplayTick(nextSpeed);
    }
  }

  /// Shows [step] of the replay on the table [from], or else on the one that is
  /// there. If it comes after the last one, two bots that still play make their
  /// next move.
  bool _applyReplaySeek(
    int step, {
    required bool stopAutoPlay,
    TableActive? from,
  }) {
    if (stopAutoPlay) {
      _stopReplayTimer();
    }
    var current = from ?? state;
    if (current is! TableActive ||
        current.mode != .replay ||
        current.replayRecord == null) {
      return false;
    }
    if (current.replayGoesOn && step > current.replayRecord!.actions.length) {
      current = _playOn(current, (_) => true);
    }
    final record = current.replayRecord!;
    final total = record.actions.length;
    final clamped = step.clamp(0, total);
    final shown = switch (_watched) {
      (:final head, p1: _, p2: _) when clamped == total => EngineOk(head),
      _ => replayToStep(_catalog, record, clamped),
    };
    // Why the bots stopped is still to be said.
    final isNews = !identical(current, state);
    switch (shown) {
      case EngineOk(:final value):
        _replayGameState = value;
        emit(
          current.copyWith(
            projectedState: _projectReplay(
              value,
              current.projectedState.viewer,
            ),
            replayStep: clamped,
            replaySpeed: _replaySpeed.at(
              _replayFlags,
              clamped,
              current.replaySpeed,
            ),
            replayTotalSteps: record.actions.length,
            replayPlaying:
                !stopAutoPlay &&
                current.replayPlaying &&
                (current.replayGoesOn || clamped < total),
            clearSelectedHand: true,
            clearSelectedAttacker: true,
            attachingEnergy: false,
            clearErrorBanner: !isNews,
          ),
        );
        return true;
      case EngineErr(:final error):
        _stopReplayTimer();
        emit(
          current.copyWith(errorBanner: error.message, replayPlaying: false),
        );
        return false;
    }
  }

  void _scheduleReplayTick(num speed) {
    _replayTimer?.cancel();
    _afterShowing = null;
    _isHeldByFlag = false;
    final interval = replayStepInterval * (1 / speed);
    _replayTimer = Timer.periodic(interval, (_) {
      if (_hasToRead(interval)) return;
      // Whoever wants it faster does not wait for what moves.
      speed > 1 ? _playNextStep() : _whenShown(_playNextStep);
    });
  }

  /// The next step of auto-play, and what a flag there says.
  void _playNextStep() {
    final current = state;
    if (isClosed ||
        current is! TableActive ||
        current.mode != .replay ||
        !current.replayPlaying) {
      _stopReplayTimer();
      return;
    }
    final nextStep = (current.replayStep ?? 0) + 1;
    final total = current.replayTotalSteps ?? 0;
    if (nextStep >= total && !current.replayGoesOn) {
      _applyReplaySeek(total, stopAutoPlay: true);
      return;
    }
    final stop = _replayFlags?.at(nextStep)?.stop;
    if (!_applyReplaySeek(nextStep, stopAutoPlay: stop == .pause) ||
        stop == .pause) {
      return;
    }
    final next = state as TableActive;
    final speed = next.replaySpeed;
    _toRead = readingTime(current, next);
    if (stop == .wait) {
      final wait = ReplayFlag.waitFor(_toRead);
      _stopReplayTimer();
      _isHeldByFlag = true;
      _replayTimer = Timer(wait, () {
        _scheduleReplayTick((state as TableActive).replaySpeed);
        _playNextStep();
      });
    } else if (speed != current.replaySpeed) {
      _scheduleReplayTick(speed);
    }
  }

  /// Puts [flag] at its step of the replay that is open, instead of the one that
  /// was there. Returns `false` if the device has no room to keep it, and it is
  /// only there until the replay closes.
  bool setReplayFlag(ReplayFlag flag) =>
      _changeFlags((_replayFlags ?? .none).put(flag));

  /// Removes the flag at [step], or all of them. Returns `false` if the device
  /// still has them, because it cannot keep the change.
  bool removeReplayFlags({int? step}) => _changeFlags(
    step == null ? .none : (_replayFlags ?? .none).without(step),
  );

  bool _changeFlags(ReplayFlags flags) {
    final current = state;
    if (current is! TableActive || current.mode != .replay) return true;
    _replayFlags = flags;
    final TableActive(:replayStep, replaySpeed: old) = current;
    final speed = _replaySpeed.at(flags, replayStep ?? 0, old);
    emit(current.copyWith(replayFlags: flags, replaySpeed: speed));
    if (current.replayPlaying && !_isHeldByFlag && speed != old) {
      _scheduleReplayTick(speed);
    }
    // Nobody can open the match of two bots again.
    return isWatchingBots ||
        (_flagStore?.save(current.replayRecord!, flags) ?? true);
  }

  /// The turn at [step] of the replay that is open.
  int replayTurnAt(int step) => switch (state) {
    TableActive(mode: .replay, :final replayRecord?) =>
      (_replayTurns ??= turnsOf(_catalog, replayRecord))[step],
    _ => 0,
  };

  /// Shows an active replay as [viewer] sees it, or with both hands open.
  void setReplayViewer(ViewerRole viewer, {bool openHands = false}) {
    final current = state;
    final replayState = _replayGameState;
    if (current is! TableActive ||
        current.mode != .replay ||
        replayState == null) {
      return;
    }
    _openHands = openHands;
    emit(
      current.copyWith(
        projectedState: _projectReplay(replayState, viewer),
        clearSelectedHand: true,
        clearSelectedAttacker: true,
        attachingEnergy: false,
      ),
    );
  }
}

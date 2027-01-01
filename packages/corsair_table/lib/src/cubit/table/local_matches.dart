part of '../table_cubit.dart';

/// Matches that run on this device: against the bot, alone, or for both sides.
mixin _LocalMatches on _TableSession, _MatchLogs, _BotTurns {
  /// Starts an offline match against [SoloBot] using [playerDeck].
  ///
  /// The same [seed] gives the same cards. See [newMatchSeed]. Unless it
  /// [replacesKept], a match that this device kept stays there until the player
  /// acts in this one. [terms] allow other decks and give head starts. A mode
  /// with fights of its own gives each a [matchId], see [resumeLocalMatch].
  ///
  /// Unless an online match has to be left first, this one is there when the
  /// call returns, so that a page that makes it can show it in its first frame.
  /// The other ways to begin a match or a replay are like that, too.
  Future<void> startSoloBot({
    required DeckList playerDeck,
    DeckList? botDeck,
    BotDifficulty difficulty = .standard,
    BotStyle style = .balanced,
    int seed = 42,
    String playerHandle = namelessPlayer,
    String botHandle = 'Solo Bot',
    bool replacesKept = true,
    MatchTerms terms = .standard,
    String? matchId,
  }) async {
    _stopSessionTimers();
    if (_isConnected) await _disconnectOnline();
    _bot = SoloBot(_catalog, difficulty: difficulty, style: style);
    final resolvedBotDeck =
        botDeck ?? _catalog.opponentDeck(against: playerDeck) ?? playerDeck;
    _startLocalMatch(
      mode: .soloBot,
      matchId: matchId ?? 'solo_$seed',
      playerDeck: playerDeck,
      opponentDeck: resolvedBotDeck,
      seed: seed,
      p1Handle: playerHandle,
      p2Handle: botHandle,
      replacesKept: replacesKept,
      terms: terms,
    );
  }

  /// Starts a single-player goldfish testing session where P2 passively passes
  /// prompts, blocks, counters, and turns. See [startSoloBot].
  Future<void> startGoldfish({
    required DeckList playerDeck,
    int seed = 42,
    String playerHandle = namelessPlayer,
    String goldfishHandle = 'Goldfish',
    bool replacesKept = true,
  }) async {
    _stopSessionTimers();
    if (_isConnected) await _disconnectOnline();
    _startLocalMatch(
      mode: .goldfish,
      matchId: 'goldfish_$seed',
      playerDeck: playerDeck,
      opponentDeck: playerDeck,
      seed: seed,
      p1Handle: playerHandle,
      p2Handle: goldfishHandle,
      replacesKept: replacesKept,
    );
  }

  /// Starts a match in which one player has both sides: [firstDeck] is that of
  /// `p1`, and [secondDeck] that of `p2`. See [TableMode.bothSides] and
  /// [startSoloBot].
  Future<void> startBothSides({
    required DeckList firstDeck,
    required DeckList secondDeck,
    required String firstHandle,
    required String secondHandle,
    int seed = 42,
    bool replacesKept = true,
  }) async {
    _stopSessionTimers();
    final generation = _reconnectGeneration;
    if (_isConnected) await _disconnectOnline();
    // Another match can have begun while the connection closed.
    if (generation != _reconnectGeneration || isClosed) return;
    _startLocalMatch(
      mode: .bothSides,
      matchId: 'both_$seed',
      playerDeck: firstDeck,
      opponentDeck: secondDeck,
      seed: seed,
      p1Handle: firstHandle,
      p2Handle: secondHandle,
      replacesKept: replacesKept,
    );
  }

  /// Whether [playAgain] works now: a match on this device is over, and it was
  /// a normal one, no try. A mode with matches of its own decides itself what is next.
  bool get canPlayAgain {
    final table = state;
    return table is TableActive &&
        table.mode.isLocal &&
        table.projectedState.isGameOver &&
        _localP1Deck != null &&
        _localP2Deck != null &&
        _tried == null &&
        _localTerms.isFair &&
        _localMatches?.slot == null;
  }

  /// Starts another match like the one that is over: the same decks and
  /// opponent, but other cards.
  Future<void> playAgain() async {
    final table = state;
    final playerDeck = _localP1Deck;
    final opponentDeck = _localP2Deck;
    if (!canPlayAgain ||
        table is! TableActive ||
        playerDeck == null ||
        opponentDeck == null) {
      return;
    }
    final playerHandle = _localP1Handle;
    final opponentHandle = _localP2Handle;
    // Gone at once, so that a second tap does not start a third match.
    _clearLocalMatch();
    if (table.mode == .bothSides) {
      await startBothSides(
        firstDeck: playerDeck,
        secondDeck: opponentDeck,
        firstHandle: playerHandle,
        secondHandle: opponentHandle,
        seed: newMatchSeed(),
        replacesKept: false,
      );
    } else if (table.mode == .goldfish) {
      await startGoldfish(
        playerDeck: playerDeck,
        seed: newMatchSeed(),
        playerHandle: playerHandle,
        goldfishHandle: opponentHandle,
        replacesKept: false,
      );
    } else {
      await startSoloBot(
        playerDeck: playerDeck,
        botDeck: opponentDeck,
        difficulty: _bot.difficulty,
        style: _bot.style,
        seed: newMatchSeed(),
        playerHandle: playerHandle,
        botHandle: opponentHandle,
        replacesKept: false,
      );
    }
  }

  /// Whether [resumeLocalMatch] can go on with a match of [mode]. It plays that
  /// match through to find out, so this is not for every frame.
  bool canResumeLocalMatch(TableMode mode) => _keptMatch(mode) != null;

  ({SavedLocalMatch saved, GameState state})? _keptMatch(TableMode mode) {
    final saved = _localMatches?.load(mode);
    if (saved == null ||
        saved.record.packVersion != _catalog.manifest.version) {
      return null;
    }
    final record = saved.record;
    final replayed = replayToStep(_catalog, record, record.actions.length);
    if (replayed is! EngineOk<GameState>) {
      return null;
    }
    final state = replayed.value;
    final isWhole =
        record.actions.isEmpty || record.actions.last.seq == state.sequence;
    return isWhole && !state.isGameOver ? (saved: saved, state: state) : null;
  }

  /// Continues the match of [mode], which [TableMode.isLocal], that this device
  /// kept.
  ///
  /// Returns `false`, and changes nothing, if there is none, if it cannot go on
  /// with the current cards, or if it is another one than [matchId].
  Future<bool> resumeLocalMatch(TableMode mode, {String? matchId}) async {
    final kept = _keptMatch(mode);
    if (kept == null ||
        (matchId != null && kept.saved.record.matchId != matchId)) {
      return false;
    }
    final (:saved, state: restored) = kept;
    final record = saved.record;
    _stopSessionTimers();
    if (_isConnected) await _disconnectOnline();
    if (isClosed) {
      return false;
    }
    _bot = SoloBot(_catalog, difficulty: saved.difficulty, style: saved.style);
    _clearLocalMatch();
    _localActions.addAll(record.actions);
    _enterLocalMatch(
      restored,
      mode: mode,
      p1Deck: record.p1Deck,
      p2Deck: record.p2Deck,
      seed: record.seed,
      p1Handle: saved.p1Handle,
      p2Handle: saved.p2Handle,
      terms: record.terms,
      resumes: true,
    );
    return true;
  }

  // ---------------------------------------------------------------------------
  // Local engine & bot / goldfish execution
  // ---------------------------------------------------------------------------

  void _startLocalMatch({
    required TableMode mode,
    required String matchId,
    required DeckList playerDeck,
    required DeckList opponentDeck,
    required int seed,
    required String p1Handle,
    required String p2Handle,
    required bool replacesKept,
    MatchTerms terms = .standard,
  }) {
    _stopReplayTimer();
    _clearLocalMatch();
    // Only people choose where there is no choice. Bots play as they learned.
    final played = terms.withChoosers(
      {_localSeat, if (mode == .bothSides) _localSeat.opponent},
      place: true,
      order: true,
    );
    final created = _engine.createMatch(
      matchId: matchId,
      p1Deck: playerDeck,
      p2Deck: opponentDeck,
      seed: seed,
      terms: played,
    );
    switch (created) {
      case EngineOk(:final value):
        _enterLocalMatch(
          value,
          mode: mode,
          p1Deck: playerDeck,
          p2Deck: opponentDeck,
          seed: seed,
          p1Handle: p1Handle,
          p2Handle: p2Handle,
          terms: played,
          keep: replacesKept || _localMatches?.load(mode) == null,
        );
      case EngineErr(:final error):
        emit(TableError(error.message));
    }
  }

  void _enterLocalMatch(
    GameState initial, {
    required TableMode mode,
    required DeckList p1Deck,
    required DeckList p2Deck,
    required int seed,
    required String p1Handle,
    required String p2Handle,
    required MatchTerms terms,
    bool keep = true,
    bool resumes = false,
  }) {
    _localMode = mode;
    _localP1Deck = p1Deck;
    _localP2Deck = p2Deck;
    _localSeed = seed;
    _localTerms = terms;
    _localP1Handle = p1Handle;
    _localP2Handle = p2Handle;
    _localState = initial;
    _logger = MatchLogger(
      _catalog,
      _tried == null ? _matchLogs : null,
      state: initial,
      record: localReplayRecord!,
      mode: _tried != null
          ? MatchRecord.tryMode
          : _localMatches?.slot ?? mode.name,
      difficulty: mode == .soloBot ? _bot.difficulty.name : null,
      style: mode == .soloBot && _bot.style != .balanced
          ? _bot.style.name
          : null,
      p1Handle: p1Handle,
      p2Handle: p2Handle,
      resumes: resumes,
      appVersion: _appVersion,
    );
    if (resumes) {
      final record = localReplayRecord!;
      for (final MatchMark(:step) in marks) {
        if (step > record.actions.length) continue;
        if (replayToStep(_catalog, record, step).valueOrNull case final at?) {
          _addCheckpoint(record, step, at);
        }
      }
    }
    var thinks = _thinksElsewhere(mode, initial);
    if (thinks && initial.pendingPrompt is ChooseTurnOrderPrompt) {
      // It is one look at the decks, and the player gets their hand after it.
      // The thread still reads the cards then.
      final seat = _localSeat.opponent;
      if (_decideHere(initial, seat) case final move?) {
        _makeBotMove(initial, seat, move);
      }
      thinks = _hasToChoose(_localState!);
    } else if (!thinks) {
      _localState = _advanceAutomatedOpponent(initial, mode);
    }
    final state = _localState!;
    _saveLog();
    if (keep) {
      _keepLocalMatch(mode);
    }
    final table = TableActive(
      mode: mode,
      projectedState: projectGameState(state, _localViewer),
      p1Handle: p1Handle,
      p2Handle: p2Handle,
      triedFrom: _tried?.step,
    );
    if (thinks) {
      _showStep(table, state);
      unawaited(_letBotThink(mode, skipsSteps: true, keep: keep));
    } else {
      _showLocalOutcome(table);
    }
  }

  /// Keeps the local match on the device, or forgets it once it is over. A try
  /// is not kept.
  @override
  void _keepLocalMatch(TableMode mode) {
    final store = _localMatches;
    final record = localReplayRecord;
    if (store == null || record == null || _tried != null) {
      return;
    }
    if (_localState?.isGameOver ?? true) {
      store.forget(mode, record.matchId);
      return;
    }
    store.save(
      SavedLocalMatch(
        mode: mode,
        difficulty: _bot.difficulty,
        style: _bot.style,
        p1Handle: _localP1Handle,
        p2Handle: _localP2Handle,
        record: record,
      ),
    );
  }

  void _applyLocalPlayerAction(TableActive current, GameAction action) {
    final local = _localState;
    if (local == null) {
      return;
    }
    final result = _orLog(
      () => _engine.applyAction(local, _localSeat, action),
      action: action,
    );
    switch (result) {
      case null:
        _saveLog();
        emit(
          current.copyWith(
            errorBanner:
                'This failed because of a mistake in the app. '
                'Please report a problem.',
            attachingEnergy: false,
          ),
        );
      case EngineOk(:final value):
        _localActions.add(
          ReplayActionEntry(
            seq: value.sequence,
            actor: _localSeat,
            action: action,
          ),
        );
        _logger?.acted(value);
        final cleared = current.copyWith(
          clearSelectedHand: true,
          clearSelectedAttacker: true,
          attachingEnergy: false,
          clearErrorBanner: true,
        );
        _stopBotTurn();
        if (_thinksElsewhere(current.mode, value)) {
          // If the page closes now, the bot makes the same moves later.
          _localState = value;
          _saveLog();
          _keepLocalMatch(current.mode);
          _showStep(cleared, value);
          final skips = opponentStepInterval == Duration.zero;
          if (!skips) _startSteps();
          unawaited(_letBotThink(current.mode, skipsSteps: skips));
          return;
        }
        final shown = [value];
        final next = _advanceAutomatedOpponent(
          value,
          current.mode,
          onStep: (action, state) {
            if (_BotTurns._isWorthAStep(action)) shown.add(state);
          },
        );
        // The match goes on at once, so that nothing is lost if the page closes
        // while the steps are shown.
        _localState = next;
        _saveLog();
        _keepLocalMatch(current.mode);
        // What the action did is seen from this side, before the table turns.
        final turns = _seatIn(next, current.mode) != _localSeat;
        if (!turns) shown.removeWhere((state) => identical(state, next));
        if (opponentStepInterval == Duration.zero || shown.isEmpty) {
          _showLocalOutcome(cleared);
          return;
        }
        _showStep(cleared, shown.removeAt(0));
        _nextSteps.addAll(shown);
        _startSteps();
      case EngineErr(:final error):
        _logger?.failed(.refused, error.message, action: action);
        _saveLog();
        emit(
          current.copyWith(
            errorBanner: error.message,
            isErrorBrief: true,
            attachingEnergy: false,
          ),
        );
    }
  }

  /// The match on this device as it is now, also while steps of the bot are
  /// still shown. `null` without such a match.
  TableActive? get localOutcome => switch (state) {
    final TableActive table => _outcomeOn(table),
    _ => null,
  };

  TableActive? _outcomeOn(TableActive table) {
    final local = _localState;
    if (local == null) return null;
    final seat = _seatIn(local, table.mode);
    final options = _engine.legalActions(local, seat);
    return table.copyWith(
      projectedState: projectGameState(local, _TableSession._viewerAt(seat)),
      opponentActing: false,
      legalHints: TableLegalHints.fromLegalActions(options),
      errorBanner: options.isEmpty && !local.isGameOver
          ? 'The match cannot go on because of a mistake in the app. '
                'Please report a problem.'
          : null,
    );
  }

  /// Shows the local match as it is now, and lets the player go on.
  @override
  void _showLocalOutcome(TableActive table) {
    if (_outcomeOn(table) case final outcome?) {
      _localSeat = outcome.bottomSeat;
      emit(outcome);
    }
  }

  GameState _advanceAutomatedOpponent(
    GameState initial,
    TableMode mode, {
    void Function(GameAction action, GameState state)? onStep,
  }) {
    final seat = _localSeat.opponent;
    var current = initial;
    for (var step = 0; step < _maxBotStepsPerTurn; step++) {
      if (current.isGameOver) {
        break;
      }
      final legal = _engine.legalActions(current, seat);
      if (legal.isEmpty) {
        break;
      }
      final planned = mode == .soloBot
          ? _orLog(() => _bot.decide(current, seat))
          : null;
      final action = switch (mode) {
        .soloBot => planned?.action,
        .goldfish => chooseGoldfishAction(current, legal),
        .bothSides || .online || .replay => null,
      };
      if (action == null) {
        break;
      }
      final applied = _orLog(
        () => _engine.applyAction(current, seat, action),
        action: action,
      );
      switch (applied) {
        case null:
          return current;
        case EngineOk(:final value):
          _localActions.add(
            ReplayActionEntry(seq: value.sequence, actor: seat, action: action),
          );
          _logger?.acted(
            value,
            bot: planned == null
                ? null
                : _orLog(() => BotThoughts.of(_catalog, current, planned)),
          );
          current = value;
          onStep?.call(action, value);
        case EngineErr(:final error):
          _logger?.failed(.botRefused, error.message, action: action);
          return current;
      }
    }
    return current;
  }

  @override
  void _clearLocalMatch() {
    _localState = null;
    _logger = null;
    _replayGameState = null;
    _replay = null;
    _watched = null;
    _openHands = false;
    _replayTurns = null;
    _replayFlags = null;
    _tried = null;
    _checkpoints = const [];
    _localSeat = .p1;
    _localMode = null;
    _localP1Deck = null;
    _localP2Deck = null;
    _onlineDeck = null;
    _localSeed = null;
    _localTerms = .standard;
    _localP1Handle = 'Player 1';
    _localP2Handle = 'Player 2';
    _localActions.clear();
  }
}

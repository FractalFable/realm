part of '../table_cubit.dart';

/// The moves of the bot, one after the other, so that they can be followed.
mixin _BotTurns on _TableSession, _MatchLogs {
  /// Shows the outcome of the bot's steps without showing the rest of them, or
  /// turns the table to the other side at once.
  void skipOpponentSteps() {
    _stopOpponentTimer();
    if (state case final TableActive table when table.opponentActing) {
      if (_botTurn == null) {
        _showLocalOutcome(table);
      } else {
        _skipsSteps = true;
        _showStep(table, _localState!);
      }
    }
  }

  void _showStep(TableActive table, GameState step) {
    final next = table.copyWith(
      projectedState: projectGameState(step, _localViewer),
      opponentActing: true,
    );
    _toRead = readingTime(table, next);
    emit(next);
  }

  /// Shows [_nextSteps] one after the other, and then the outcome.
  void _startSteps() {
    _isStepDue = false;
    _afterShowing = null;
    _opponentTimer?.cancel();
    _opponentTimer = Timer.periodic(
      opponentStepInterval,
      (_) => _hasToRead(opponentStepInterval)
          ? null
          : _whenShown(_showNextStepNow),
    );
  }

  /// The one after it has its whole time again, also if this one came late.
  void _showNextStepNow() {
    _startSteps();
    _showNextStep();
  }

  void _showNextStep() {
    final table = state;
    if (table is! TableActive) {
      _stopOpponentTimer();
    } else if (_nextSteps.isNotEmpty) {
      _showStep(table, _nextSteps.removeAt(0));
    } else if (_botTurn == null) {
      skipOpponentSteps();
    } else {
      _isStepDue = true;
    }
  }

  /// That the bot lets an attack through is seen from its outcome.
  static bool _isWorthAStep(GameAction action) => switch (action) {
    PassCounterStepAction() => false,
    DeclareBlockerAction(:final blockerInstanceId) => blockerInstanceId != null,
    _ => true,
  };

  /// Whether the bot has to choose something in [state] that it thinks about
  /// elsewhere. The other levels take no time.
  bool _thinksElsewhere(TableMode mode, GameState state) {
    final open = _openBotThinker;
    if (open == null || mode != .soloBot || _bot.difficulty != .planning) {
      return false;
    }
    _botThinker ??= open(_catalog);
    return _hasToChoose(state);
  }

  bool _hasToChoose(GameState state) =>
      !state.isGameOver &&
      _engine.legalActions(state, _localSeat.opponent).isNotEmpty;

  /// Makes the moves of the bot one after the other, as they come. Each is shown
  /// like in `_applyLocalPlayerAction`, unless it [skipsSteps]. Unless it is to
  /// [keep] the match, the one that the device has stays there.
  Future<void> _letBotThink(
    TableMode mode, {
    required bool skipsSteps,
    bool keep = true,
  }) async {
    final turn = _botTurn = Object();
    _skipsSteps = skipsSteps;
    final seat = _localSeat.opponent;
    var isDone = false;
    for (var step = 0; step < _maxBotStepsPerTurn && !isDone; step++) {
      final move = await _nextBotMove(seat);
      // The match has ended or gone on without this move.
      if (isClosed || !identical(turn, _botTurn)) return;
      final before = _localState!;
      if (move == null || !_makeBotMove(before, seat, move)) break;
      final after = _localState!;
      isDone = !_hasToChoose(after);
      // The last one is seen as the outcome.
      if (!isDone && !_skipsSteps && _isWorthAStep(move.action)) {
        _nextSteps.add(after);
        if (_isStepDue) {
          _startSteps();
          _showNextStep();
        }
      }
    }
    _botTurn = null;
    _saveLog();
    if (keep) _keepLocalMatch(mode);
    if (_skipsSteps || _isStepDue) {
      _showNextStep();
    } else if (_localState!.isGameOver) {
      // Only a new state tells a mode of the result, and the player may leave
      // before the next step is due. So this one comes early.
      _startSteps();
      _showNextStep();
    }
  }

  /// `null` if the bot fails. The log says why.
  Future<BotMove?> _nextBotMove(PlayerSeat seat) async {
    final before = _localState!;
    try {
      return await _botThinker!.decide(localReplayRecord!, seat, (
        difficulty: _bot.difficulty,
        style: _bot.style,
      ));
      // Whatever it is, the bot can still think here.
      // ignore: avoid_catches_without_on_clauses
    } catch (error, trace) {
      if (isClosed || !identical(before, _localState)) return null;
      addError(error, trace);
      return _decideHere(before, seat);
    }
  }

  BotMove? _decideHere(GameState state, PlayerSeat seat) => _orLog(() {
    final planned = _bot.decide(state, seat);
    return BotMove(
      planned.action,
      thoughts: BotThoughts.of(_catalog, state, planned),
    );
  });

  bool _makeBotMove(GameState before, PlayerSeat seat, BotMove move) {
    final BotMove(:action, :thoughts) = move;
    final applied = _orLog(
      () => _engine.applyAction(before, seat, action),
      action: action,
    );
    switch (applied) {
      case null:
        return false;
      case EngineOk(:final value):
        _localActions.add(
          ReplayActionEntry(seq: value.sequence, actor: seat, action: action),
        );
        _logger?.acted(value, bot: thoughts);
        _localState = value;
        return true;
      case EngineErr(:final error):
        _logger?.failed(.botRefused, error.message, action: action);
        return false;
    }
  }

  /// Who plays in a match of [mode] that has come to [state]: with both sides,
  /// whoever has to decide. Once it is over, the table stays as it is.
  PlayerSeat _seatIn(GameState state, TableMode mode) =>
      mode == .bothSides ? state.waitsFor ?? _localSeat : _localSeat;

  void _stopOpponentTimer() {
    _opponentTimer?.cancel();
    _opponentTimer = null;
    _nextSteps.clear();
    _isStepDue = false;
    _afterShowing = null;
    _toRead = .zero;
  }

  /// Nobody waits any more for what the bot still thinks about.
  void _stopBotTurn() {
    _stopOpponentTimer();
    _botTurn = null;
  }

  /// Its thread keeps all cards, which is a lot for a phone.
  void _closeBotThinker() {
    _botThinker?.close();
    _botThinker = null;
  }
}

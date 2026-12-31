part of '../table_cubit.dart';

/// What the device keeps of a match: its log, its replay, and checkpoints.
mixin _MatchLogs on _TableSession {
  /// Returns a [ReplayRecord] for the current local solo or goldfish match,
  /// or `null` when no local match is loaded.
  ReplayRecord? get localReplayRecord {
    final local = _localState;
    final p1Deck = _localP1Deck;
    final p2Deck = _localP2Deck;
    final seed = _localSeed;
    if (local == null || p1Deck == null || p2Deck == null || seed == null) {
      return null;
    }
    return ReplayRecord(
      matchId: local.matchId,
      packVersion: _catalog.manifest.version,
      seed: seed,
      p1Deck: p1Deck,
      p2Deck: p2Deck,
      actions: List<ReplayActionEntry>.of(_localActions),
      terms: _localTerms,
    );
  }

  /// The private log of the current solo or goldfish match, with the hidden cards
  /// of both players, or `null` when no such match is loaded. Only for a report
  /// that the player asks for. A [note] says what is wrong, and stays in the log.
  MatchRecord? matchLog({String? note}) {
    final logger = _logger;
    final record = localReplayRecord;
    if (logger == null || record == null) {
      return null;
    }
    if (note != null) {
      logger
        ..addNote(note)
        ..save(record);
    }
    return logger.logOf(record);
  }

  /// Whether [markMoment], or [markOnlineMoment] in an online match, works at
  /// this table.
  bool get canMarkMoment => _logger != null || _canMarkOnline;

  bool get _canMarkOnline => switch (state) {
    TableActive(mode: .online, :final projectedState) =>
      _matchReplays != null &&
          projectedState.viewer.seat != null &&
          !projectedState.isGameOver,
    _ => false,
  };

  /// Marks what the player sees now in an online match, for its replay. The
  /// opponent does not get to know, and going back works only from the replay,
  /// once the match is over. Returns why it failed, or `null`.
  Future<String?> markOnlineMoment() async {
    final table = state;
    final replays = _matchReplays;
    if (!_canMarkOnline || table is! TableActive || replays == null) {
      return 'This match cannot have checkpoints.';
    }
    final ProjectedGameState(:matchId, :sequence) = table.projectedState;
    return (await replays.setCheckpoint(
      matchId,
      sequence,
    )).errorOrNull?.message;
  }

  /// The moments that the player marked in this match.
  List<MatchMark> get marks => _logger?.marks ?? const [];

  /// The moments to which `backToCheckpoint` can go, the newest last: those that
  /// the player marked in this match, and in every try that came from it.
  List<Checkpoint> get checkpoints => _checkpoints;

  /// Whether `backToCheckpoint` works now. The match that counts has to end
  /// first, but a try can be left at any time.
  bool get canGoBackToCheckpoint => switch (state) {
    TableActive(
      mode: .soloBot || .goldfish || .bothSides,
      :final isTry,
      :final projectedState,
    ) =>
      _checkpoints.isNotEmpty && (isTry || projectedState.isGameOver),
    _ => false,
  };

  /// Marks what the player sees now: as one of the [checkpoints] unless the
  /// match is over, and in the private log, so that it is easy to find there.
  /// Returns `false` if there is no such log or no room in it.
  bool markMoment() {
    final logger = _logger;
    final record = localReplayRecord;
    final table = state;
    if (logger == null || record == null || table is! TableActive) {
      return false;
    }
    // The match can be ahead of what is shown.
    final seen = table.projectedState.sequence;
    final step = record.actions.where((entry) => entry.seq <= seen).length;
    final shown = step == record.actions.length
        ? _localState
        : replayToStep(_catalog, record, step).valueOrNull;
    if (shown == null || !logger.mark(shown, step)) {
      return false;
    }
    logger.save(record);
    _addCheckpoint(record, step, shown);
    return true;
  }

  void _addCheckpoint(ReplayRecord record, int step, GameState shown) {
    if (shown.isGameOver) {
      return;
    }
    final checkpoint = Checkpoint(
      start: _upTo(record, step),
      replayStep: _tried?.step ?? step,
      turn: shown.turnNumber,
      viewer: _tried?.viewer ?? .p1,
      p1Life: shown.p1.life.length,
      p2Life: shown.p2.life.length,
    );
    if (!_checkpoints.any(checkpoint.isSameAs)) {
      _checkpoints = List.unmodifiable([..._checkpoints, checkpoint]);
    }
  }

  static ReplayRecord _upTo(ReplayRecord record, int step) => ReplayRecord(
    matchId: record.matchId,
    packVersion: record.packVersion,
    seed: record.seed,
    p1Deck: record.p1Deck,
    p2Deck: record.p2Deck,
    actions: record.actions.take(step).toList(),
    terms: record.terms,
  );

  /// The private logs of the last matches on this device, the newest last.
  List<MatchRecord> loadMatchLogs() => _matchLogs?.loadAll() ?? const [];

  /// The private log called [id], if this version can read it.
  MatchRecord? loadMatchLog(String id) => _matchLogs?.load(id);

  /// The [MatchRecord.id] of each match that [loadMatchLogs] can give.
  List<String> get matchLogIds => _matchLogs?.ids ?? const [];

  /// Keeps the private log on the device.
  void _saveLog() {
    if (localReplayRecord case final record?) {
      _logger?.save(record);
    }
  }

  /// What [run] gives, or `null` if the app fails there. The log says why.
  T? _orLog<T extends Object>(T? Function() run, {GameAction? action}) {
    try {
      return run();
      // Whatever it is, the match has to be in a log that can be reported.
      // ignore: avoid_catches_without_on_clauses
    } catch (error, trace) {
      _logger?.failed(
        .crashed,
        '$error\n${'$trace'.split('\n').take(12).join('\n')}',
        action: action,
      );
      addError(error, trace);
      return null;
    }
  }
}

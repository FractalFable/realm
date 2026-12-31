import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart' show Err, Ok;

import '../look/player_looks.dart';
import '../repositories/local_match_store.dart';
import '../repositories/match_log_store.dart';
import '../repositories/match_picture_repository.dart';
import '../repositories/match_replay_repository.dart';
import '../repositories/match_repository.dart';
import '../repositories/replay_flag_store.dart';
import '../ui/table_effects.dart' show timeToRead;
import 'checkpoint.dart';
import 'match_logger.dart';
import 'replay_flags.dart';
import 'table_state.dart';

/// Maximum automated opponent actions stepped in a single turn sequence.
const int _maxBotStepsPerTurn = 512;

/// How long to wait before each try to get a lost connection back.
Iterable<Duration> get _reconnectDelays sync* {
  yield const Duration(milliseconds: 500);
  yield const Duration(seconds: 1);
  yield const Duration(seconds: 2);
  // For at least 10 minutes. The server says how the match ended if it did not
  // wait that long.
  for (var tries = 0; tries < 150; tries++) {
    yield const Duration(seconds: 4);
  }
}

/// A random seed for `TableCubit.startSoloBot` and `TableCubit.startGoldfish`,
/// so that each match has other cards.
// Not `1 << 32`, which is 0 in a browser.
int newMatchSeed() => 1 + Random().nextInt(0xFFFFFFFF);

/// A replay with what is needed to play on from it.
typedef _OpenReplay = ({
  ReplayRecord record,
  String p1Handle,
  String p2Handle,

  /// `goldfish` if the opponent only passed, `bothSides` if one player had both,
  /// and otherwise `soloBot`.
  TableMode mode,

  /// How well the bot played, or `null` if it was a person.
  BotDifficulty? difficulty,

  /// What the bot likes.
  BotStyle style,

  /// Who plays, if both are bots. Then there is no `difficulty`.
  ({BotPlayer p1, BotPlayer p2})? bots,

  /// See [TableActive.replayOwnSeat].
  PlayerSeat? own,

  /// See [TableActive.looks].
  Map<PlayerSeat, MatchLook>? looks,
  Map<String, Uint8List> lookPictures,
});

/// Coordinates solo bot, goldfish, both sides, online WebSocket, and deterministic replay
/// match sessions for `GameTableScreen`.
class TableCubit extends Cubit<TableState> {
  /// Creates a [TableCubit] backed by [catalog] and an optional
  /// online repository for online play.
  ///
  /// With a local match store, a solo or goldfish match that is still going on
  /// can be continued with [resumeLocalMatch] after the page has closed. The
  /// match log store keeps what [matchLog] gives, also of matches that are over.
  /// The match replay repository has the checkpoints and replays of online
  /// matches; without it, there are none.
  /// The flag store keeps the flags of replays; without it, they go with the
  /// replay.
  /// `appVersion` is the build of the app, for those logs. Tests can give
  /// another [engine].
  ///
  /// The `playerLooks` are what the opponent sees in an online match. Without
  /// the match picture repository, nobody's own pictures are shown there.
  ///
  /// With `openBotThinker`, the bot of a match plans its moves there, so that the
  /// table stays free. Otherwise all of them are made at once.
  TableCubit({
    required CardCatalog catalog,
    this._onlineRepository,
    this._matchReplays,
    this._localMatches,
    this._matchLogs,
    this._flagStore,
    this._appVersion,
    this._openBotThinker,
    this._playerLooks,
    this._matchPictures,
    GameEngine? engine,
    this.replayStepInterval = const Duration(milliseconds: 900),
    this.emoteDisplayDuration = const Duration(seconds: 3),
    this.botEmoteDelay = const Duration(milliseconds: 1200),
    this.emoteCooldown = MatchEmote.cooldown,
    this.opponentStepInterval = Duration.zero,
    Future<void> Function(Duration delay)? reconnectDelay,
    this._nowMs = _systemNowMs,
  }) : _catalog = catalog,
       _engine = engine ?? GameEngine(catalog),
       _bot = SoloBot(catalog),
       _reconnectDelay = reconnectDelay ?? Future<void>.delayed,
       super(const TableIdle()) {
    _playerLooks?.addListener(_updateLooks);
  }

  final CardCatalog _catalog;
  final GameEngine _engine;
  SoloBot _bot;
  final MatchSessionRepository? _onlineRepository;
  final MatchReplayRepository? _matchReplays;
  final LocalMatchStore? _localMatches;
  final MatchLogStore? _matchLogs;
  final ReplayFlagStore? _flagStore;
  final String? _appVersion;
  final OpenBotThinker? _openBotThinker;
  final PlayerLooks? _playerLooks;
  final MatchPictureRepository? _matchPictures;
  BotThinker? _botThinker;
  MatchLogger? _logger;
  final Future<void> Function(Duration delay) _reconnectDelay;
  final int Function() _nowMs;

  static int _systemNowMs() => DateTime.now().millisecondsSinceEpoch;

  /// Difficulty tier of the active [SoloBot] instance.
  @visibleForTesting
  BotDifficulty get botDifficulty => _bot.difficulty;

  /// What the bot likes in a solo match.
  @visibleForTesting
  BotStyle get botStyle => _bot.style;

  /// Base interval per replay step at `1x` auto-play speed.
  final Duration replayStepInterval;

  /// How long a reaction is shown.
  final Duration emoteDisplayDuration;

  /// How long the bot waits before it answers a reaction.
  final Duration botEmoteDelay;

  /// How long the viewer has to wait between two reactions.
  final Duration emoteCooldown;

  /// How long the coach of an online match may take.
  static const coachPatience = Duration(seconds: 20);

  /// How long each step of the bot is shown before the next. With zero, only the
  /// outcome of all of them is shown.
  final Duration opponentStepInterval;

  StreamSubscription<MatchServerMessage>? _onlineSubscription;
  StreamSubscription<void>? _disconnectSubscription;

  /// What the coach of an online match has not answered yet.
  ({int sequence, Completer<CoachAdvice?> answer})? _coachQuestion;
  Timer? _replayTimer;
  final Map<PlayerSeat, Timer> _emoteTimers = {};
  Timer? _emoteCooldownTimer;
  Timer? _botEmoteTimer;
  Timer? _opponentTimer;

  /// Steps of the bot that come after the one at the table.
  final List<GameState> _nextSteps = [];

  /// The step at the table was shown long enough, but there is no other yet.
  bool _isStepDue = false;

  /// After how many intervals the next step comes, if the last one revealed
  /// cards that the player has to read first.
  int _stepsToWait = 0;

  /// The turn that the bot thinks about elsewhere, or `null`. Another one means
  /// that nobody waits for the answer any more.
  Object? _botTurn;

  /// The player wants to see only the outcome of [_botTurn].
  bool _skipsSteps = false;
  GameState? _localState;
  GameState? _replayGameState;

  /// The replay that is open, or from which this match goes on.
  _OpenReplay? _replay;

  /// The match up to where this one goes on, the step of [_replay] for that,
  /// who looked at it then, and who plays from there on.
  ({ReplayRecord start, int step, ViewerRole viewer, TableMode mode})? _tried;

  /// The two bots whose match is shown, and how far they have played. Each move
  /// is only made when somebody wants to see it.
  ({SoloBot p1, SoloBot p2, GameState head})? _watched;

  /// Whether the viewer of the replay sees both hands, also after a try.
  bool _openHands = false;

  /// The turn at each step of the replay, once somebody goes from turn to turn.
  List<int>? _replayTurns;

  /// The flags of [_replay], also during a try from it. `null` if it was not
  /// open yet, so that nobody has loaded them.
  ReplayFlags? _replayFlags;

  /// Whether [_replayTimer] is for the time that a flag holds the replay.
  bool _isHeldByFlag = false;

  /// The flag that said last how fast the replay plays, and what the player has
  /// chosen where none does.
  ReplayFlag? _speedFlag;
  num _ownSpeed = 1;

  /// How long a flag can hold a replay that then goes on by itself.
  static const replayFlagWait = Duration(seconds: 3);

  /// See [checkpoints].
  List<Checkpoint> _checkpoints = const [];

  /// Where the player sits in a match on this device. With both sides, it is the
  /// one at the bottom of the table.
  PlayerSeat _localSeat = .p1;
  ViewerRole get _localViewer => _viewerAt(_localSeat);
  static ViewerRole _viewerAt(PlayerSeat seat) => seat == .p1 ? .p1 : .p2;
  TableMode? _localMode;
  DeckList? _localP1Deck;
  DeckList? _localP2Deck;

  /// The own deck in the online match, once the server has told it.
  DeckList? _onlineDeck;
  int? _localSeed;
  MatchTerms _localTerms = .standard;
  String _localP1Handle = 'Player 1';
  String _localP2Handle = 'Player 2';
  final List<ReplayActionEntry> _localActions = [];
  String? _activeMatchId;
  int _reconnectGeneration = 0;
  bool _initialConnectSucceeded = false;
  bool _reconnecting = false;
  bool _p1Connected = true;
  bool _p2Connected = true;
  int? _p1ReconnectDeadlineMs;
  int? _p2ReconnectDeadlineMs;
  bool _emotesMuted = false;

  /// How the sides of the online match look, or `null` if the server of this
  /// connection has not said it.
  Map<PlayerSeat, MatchLook>? _looks;

  /// What this connection has told the server about the look of the player.
  MatchLook? _toldLook;

  /// The own pictures that the server has, for this connection.
  Map<MatchPictureKind, String> _givenPictures = {};

  /// How often each could not be given to it.
  Map<String, int> _giveTries = {};

  /// Those that it had no more although it was given them.
  final Set<String> _lostPictures = {};
  bool _isGivingPicture = false;

  /// See [TableActive.lookPictures].
  Map<String, Uint8List> _lookPictures = const {};

  /// Those that are on their way, and how often each was asked for.
  final Set<String> _comingPictures = {};
  Map<String, int> _pictureTries = {};
  static const _maxPictureTries = 3;

  /// Active card catalog used to render cards and resolve rules.
  CardCatalog get catalog => _catalog;

  /// The whole deck of the side at the bottom of [table], or `null` where that
  /// is not known, or is not for the viewer: they have to see the hand, too.
  DeckList? deckSeenOn(TableActive table) {
    final seat = table.bottomSeat;
    if (table.bottomBoard.visibleHand == null) return null;
    final (p1, p2) = switch (table.mode) {
      .online => (_onlineDeck, _onlineDeck),
      .replay => (table.replayRecord?.p1Deck, table.replayRecord?.p2Deck),
      .soloBot || .goldfish || .bothSides => (_localP1Deck, _localP2Deck),
    };
    return seat == .p1 ? p1 : p2;
  }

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

  /// Whether [openOnlineReplay] works: an online match is over.
  bool get canOpenOnlineReplay => switch (state) {
    TableActive(mode: .online, :final projectedState) =>
      _matchReplays != null && projectedState.isGameOver,
    _ => false,
  };

  /// Leaves the online match that is over, and opens its replay instead.
  /// Returns why it failed, or `null`.
  Future<String?> openOnlineReplay() async {
    final table = state;
    final replays = _matchReplays;
    if (!canOpenOnlineReplay || table is! TableActive || replays == null) {
      return null;
    }
    final generation = _reconnectGeneration;
    final answer = await replays.getReplay(table.projectedState.matchId);
    // The player has left meanwhile, or the rematch has begun.
    if (isClosed || generation != _reconnectGeneration) {
      return null;
    }
    switch (answer) {
      case Err(:final error):
        return error.message;
      case Ok(:final value):
        await loadReplay(
          record: value.record,
          p1Handle: table.p1Handle,
          p2Handle: table.p2Handle,
          viewer: table.projectedState.viewer,
          looks: table.looks,
          lookPictures: table.lookPictures,
        );
        return null;
    }
  }

  /// The moments that the player marked in this match.
  List<MatchMark> get marks => _logger?.marks ?? const [];

  /// The moments to which [backToCheckpoint] can go, the newest last: those that
  /// the player marked in this match, and in every try that came from it.
  List<Checkpoint> get checkpoints => _checkpoints;

  /// Whether [backToCheckpoint] works now. The match that counts has to end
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
            start: _upTo(record, step),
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
  _OpenReplay _localReplay(ReplayRecord record) => (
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
        start: _upTo(replay.record, step),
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

  /// Begins the try of [playFromHere] or [backToCheckpoint] again.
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
    _OpenReplay replay,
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

  /// Connects to an authoritative online match session for [matchId].
  Future<void> joinOnlineMatch({required String matchId}) async {
    final repository = _onlineRepository;
    if (repository == null) {
      emit(const TableError('Online match transport is not configured.'));
      return;
    }
    _stopSessionTimers();
    final generation = _reconnectGeneration;
    _activeMatchId = matchId;
    final hasLeft = _disconnectOnline();
    // Not only once the last connection has closed: the page is there already.
    if (!isClosed) emit(TableConnecting(matchId: matchId));
    await hasLeft;
    if (isClosed || generation != _reconnectGeneration) return;
    _closeBotThinker();
    _clearLocalMatch();
    _p1Connected = _p2Connected = true;
    _p1ReconnectDeadlineMs = _p2ReconnectDeadlineMs = null;
    _emotesMuted = false;
    _forgetToldLook();
    _lookPictures = const {};
    _comingPictures.clear();
    _onlineSubscription = repository.messages.listen(
      _handleServerMessage,
      onError: (Object error) =>
          unawaited(_onUnexpectedDisconnect(generation, error: error)),
    );
    _disconnectSubscription = repository.disconnects.listen(
      (_) => unawaited(_onUnexpectedDisconnect(generation)),
    );
    try {
      await repository.connect(matchId);
      if (generation != _reconnectGeneration) return;
      if (isClosed) {
        await repository.disconnect();
        return;
      }
      _initialConnectSucceeded = true;
      // Repository implementations may throw platform-specific connection errors.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      if (generation == _reconnectGeneration) {
        _cancelReconnect();
        await _disconnectOnline();
        if (!isClosed) {
          emit(TableError('Failed to connect to match "$matchId": $error'));
        }
      }
    }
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
  Future<void> loadPlayedMatch(MatchRecord played) => loadReplay(
    record: played.replay,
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
    _OpenReplay replay, {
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
        _speedFlag = null;
        _ownSpeed = 1;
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
            replaySpeed: _speedAt(clamped, 1),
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
    final turns = _replayTurns ??= _turnsOf(current.replayRecord!);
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

  /// The turn at each step of [record], from step 0 on.
  List<int> _turnsOf(ReplayRecord record) {
    final engine = GameEngine(_catalog, writesLog: false);
    var state = engine
        .createMatch(
          matchId: record.matchId,
          p1Deck: record.p1Deck,
          p2Deck: record.p2Deck,
          seed: record.seed,
          terms: record.terms,
        )
        .valueOrNull;
    final turns = [state?.turnNumber ?? 0];
    for (final ReplayActionEntry(:actor, :action) in record.actions) {
      if (state != null) {
        state = engine.replayAction(state, actor, action).valueOrNull;
      }
      turns.add(state?.turnNumber ?? turns.last);
    }
    return turns;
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

  /// How fast a replay can play, in the order in which
  /// [toggleReplaySpeed] goes through them.
  static const List<num> replaySpeeds = [1, 2, 0.5];

  /// Plays a replay at the next of [replaySpeeds].
  void toggleReplaySpeed() {
    final current = state;
    if (current is! TableActive || current.mode != .replay) {
      return;
    }
    final next = replaySpeeds.indexOf(current.replaySpeed) + 1;
    final nextSpeed = replaySpeeds[next % replaySpeeds.length];
    if (_speedFlag == null) _ownSpeed = nextSpeed;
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
            replaySpeed: _speedAt(clamped, current.replaySpeed),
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
    _stopReplayTimer();
    final intervalMs = (replayStepInterval.inMilliseconds / speed).round();
    final interval = Duration(milliseconds: intervalMs < 1 ? 1 : intervalMs);
    _replayTimer = Timer.periodic(interval, (_) => _playNextStep());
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
    if (!_applyReplaySeek(nextStep, stopAutoPlay: stop == .pause)) return;
    final speed = (state as TableActive).replaySpeed;
    if (stop == .wait) {
      _stopReplayTimer();
      _isHeldByFlag = true;
      _replayTimer = Timer(replayFlagWait, () {
        _scheduleReplayTick((state as TableActive).replaySpeed);
        _playNextStep();
      });
    } else if (stop != .pause && speed != current.replaySpeed) {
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
    final speed = _speedAt(current.replayStep ?? 0, current.replaySpeed);
    emit(current.copyWith(replayFlags: flags, replaySpeed: speed));
    if (current.replayPlaying &&
        !_isHeldByFlag &&
        speed != current.replaySpeed) {
      _scheduleReplayTick(speed);
    }
    // Nobody can open the match of two bots again.
    return isWatchingBots ||
        (_flagStore?.save(current.replayRecord!, flags) ?? true);
  }

  /// How fast the replay plays at [step], if it was [now] until then. What the
  /// player chooses counts until the replay gets to another flag with a speed,
  /// or back before the one that it has passed.
  num _speedAt(int step, num now) {
    final flag = _replayFlags?.speedAt(step);
    final old = _speedFlag;
    _speedFlag = flag;
    return flag?.step == old?.step && flag?.speed == old?.speed
        ? now
        : flag?.speed ?? _ownSpeed;
  }

  /// The turn at [step] of the replay that is open.
  int replayTurnAt(int step) => switch (state) {
    TableActive(mode: .replay, :final replayRecord?) =>
      (_replayTurns ??= _turnsOf(replayRecord))[step],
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

  /// Submits [action] for the active player in local or online modes.
  Future<void> submitAction(GameAction action) async {
    final current = state;
    if (current is! TableActive || !current.isPlaying) {
      return;
    }
    // Nobody has to wait for the bot to give up.
    if (current.opponentActing && action is! ConcedeAction) {
      return;
    }
    // The bot has already won, only it has not been seen yet.
    if (current.opponentActing && (_localState?.isGameOver ?? false)) {
      skipOpponentSteps();
      return;
    }

    switch (current.mode) {
      case .soloBot || .goldfish || .bothSides:
        _applyLocalPlayerAction(current, action);
      case .online:
        if (current.reconnecting) {
          emit(
            current.copyWith(
              errorBanner: 'Wait until the connection is back.',
              isErrorBrief: true,
            ),
          );
          return;
        }
        final repository = _onlineRepository;
        if (repository == null) {
          emit(
            current.copyWith(
              errorBanner: 'Online match transport is not configured.',
            ),
          );
          return;
        }
        emit(
          current.copyWith(
            clearSelectedHand: true,
            clearSelectedAttacker: true,
            attachingEnergy: false,
            clearErrorBanner: true,
          ),
        );
        try {
          await repository.send(
            SubmitMatchActionMessage(
              expectedSequence: current.projectedState.sequence,
              action: action,
            ),
          );
          // Transport send errors are surfaced cleanly in the banner.
          // ignore: avoid_catches_without_on_clauses
        } catch (error) {
          final latest = state;
          if (!isClosed && latest is TableActive) {
            emit(
              latest.copyWith(errorBanner: 'Failed to submit action: $error'),
            );
          }
        }
      case .replay:
        break;
    }
  }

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
    final projected = projectGameState(step, _localViewer);
    if (opponentStepInterval > Duration.zero) {
      _stepsToWait =
          (timeToRead(table.projectedState, projected).inMicroseconds /
                  opponentStepInterval.inMicroseconds)
              .ceil();
    }
    emit(table.copyWith(projectedState: projected, opponentActing: true));
  }

  /// Shows [_nextSteps] one after the other, and then the outcome.
  void _startSteps() {
    _isStepDue = false;
    _opponentTimer?.cancel();
    _opponentTimer = Timer.periodic(
      opponentStepInterval,
      (_) => _stepsToWait > 1 ? _stepsToWait-- : _showNextStep(),
    );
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

  /// Toggles attach-Energy targeting mode in a phase that allows it.
  void toggleAttachEnergyMode() {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    if (current.attachingEnergy) {
      emit(current.copyWith(attachingEnergy: false, clearErrorBanner: true));
      return;
    }
    if (!current.allows(.attach, _catalog)) {
      return;
    }
    if (current.bottomBoard.activeEnergy <= 0) {
      emit(
        current.copyWith(
          errorBanner: 'No active ${_catalog.words.energy} left.',
          isErrorBrief: true,
        ),
      );
      return;
    }
    emit(
      current.copyWith(
        attachingEnergy: true,
        clearSelectedHand: true,
        clearSelectedAttacker: true,
        clearErrorBanner: true,
      ),
    );
  }

  /// Selects or deselects a card in the viewer's hand.
  void selectHandCard(String? instanceId) {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    final nextId = instanceId == current.selectedHandInstanceId
        ? null
        : instanceId;
    emit(
      current.copyWith(
        selectedHandInstanceId: nextId,
        clearSelectedHand: nextId == null,
        clearSelectedAttacker: true,
        attachingEnergy: false,
        clearErrorBanner: true,
      ),
    );
  }

  /// Selects or deselects a card on the viewer's board, to attack with it or to
  /// use its ability. A Stage can only do the latter.
  void selectAttacker(String? instanceId) {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    final nextId = instanceId == current.selectedAttackerInstanceId
        ? null
        : instanceId;
    emit(
      current.copyWith(
        selectedAttackerInstanceId: nextId,
        clearSelectedAttacker: nextId == null,
        clearSelectedHand: true,
        attachingEnergy: false,
        clearErrorBanner: true,
      ),
    );
  }

  /// Clears any active hand selection, attacker selection, or attach-Energy
  /// mode.
  void clearSelection() {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    if (current.selectedHandInstanceId == null &&
        current.selectedAttackerInstanceId == null &&
        !current.attachingEnergy) {
      return;
    }
    emit(
      current.copyWith(
        clearSelectedHand: true,
        clearSelectedAttacker: true,
        attachingEnergy: false,
        clearErrorBanner: true,
      ),
    );
  }

  /// Handles tapping a board card [instanceId] based on current selection mode:
  /// - Resolves a single-target [SelectTargetsPrompt] if eligible,
  /// - Declares a Blocker during the defender's Block Step,
  /// - Attaches +1 Energy when `attachingEnergy` is active,
  /// - Declares an attack when an attacker is selected and an opponent card is
  ///   tapped, or
  /// - Selects/deselects a card on the viewer's board.
  Future<void> tapBoardTarget(String instanceId) async {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }

    final viewerSeat = current.projectedState.viewer.seat!;

    // 1. Target selection prompt.
    if (current.projectedState.pendingPrompt
        case VisiblePrompt(:final SelectTargetsPrompt prompt)
        when prompt.player == viewerSeat) {
      if (prompt.candidateInstanceIds.contains(instanceId) &&
          prompt.maxTargets == 1) {
        await submitAction(
          SelectTargetsAction(targetInstanceIds: [instanceId]),
        );
      }
      return;
    }

    // 2. Block Step: tapping one of our active Blockers declares a block.
    final battle = current.projectedState.battle;
    if (battle != null &&
        battle.step == .block &&
        battle.defenderSeat == viewerSeat) {
      final found = current.projectedState.findInPlay(instanceId);
      if (found != null && found.$1 == viewerSeat) {
        final card = found.$2;
        if (current.projectedState.isBlocker(card, _catalog)) {
          await submitAction(
            DeclareBlockerAction(blockerInstanceId: card.instanceId),
          );
        }
      }
      return;
    }

    // 3. Attach Energy mode.
    if (current.attachingEnergy) {
      await submitAction(AttachEnergyAction(targetInstanceId: instanceId));
      return;
    }

    final found = current.projectedState.findInPlay(instanceId);
    if (found == null) {
      return;
    }
    final owner = found.$1;

    // 4. Attack declaration when an attacker is already selected.
    final attackerId = current.selectedAttackerInstanceId;
    if (attackerId != null) {
      if (instanceId == attackerId) {
        selectAttacker(null);
        return;
      }
      if (owner != viewerSeat) {
        // A chosen Stage is there for its ability. It never attacks.
        final chosen = current.projectedState.findInPlay(attackerId)?.$2;
        if (chosen != null && _catalog.require(chosen.cardId).type == .stage) {
          return;
        }
        await submitAction(
          DeclareAttackAction(
            attackerInstanceId: attackerId,
            targetInstanceId: instanceId,
          ),
        );
        return;
      }
      // Tapped another friendly card: switch the selection.
      selectAttacker(instanceId);
      return;
    }

    // 5. Default: select a friendly card, to attack or to use its ability.
    if (owner == viewerSeat && current.isViewerMainPhase) {
      selectAttacker(instanceId);
    }
  }

  /// Activates an `[Activate: Main]` ability on [sourceId].
  Future<void> activateAbility(String sourceId, String abilityId) =>
      submitAction(
        ActivateAbilityAction(sourceInstanceId: sourceId, abilityId: abilityId),
      );

  /// Ends the phase that the viewer's turn is in, which often ends the turn.
  Future<void> endTurn() => submitAction(const EndMainPhaseAction());

  /// Concedes the active match.
  Future<void> concede() => submitAction(const ConcedeAction());

  /// Sends [emote] to the opponent, unless the last one was only just now. The
  /// bot answers some of them.
  Future<void> sendEmote(MatchEmote emote) async {
    final current = state;
    if (current is! TableActive ||
        !current.hasReactions ||
        current.reconnecting ||
        current.emoteCoolingDown) {
      return;
    }
    if (current.mode == .soloBot) {
      _startEmoteCooldown();
      final bot = _localSeat.opponent;
      _showEmote(_localSeat, emote);
      _botEmoteTimer?.cancel();
      if (_botAnswerTo(emote) case final answer?) {
        _botEmoteTimer = Timer(botEmoteDelay, () => _showEmote(bot, answer));
      }
      return;
    }
    final repository = _onlineRepository;
    if (repository == null) return;
    final generation = _reconnectGeneration;
    _startEmoteCooldown();
    try {
      await repository.send(SendEmoteMessage(emote: emote));
      // Repository implementations may throw platform-specific transport errors.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      if (isClosed || generation != _reconnectGeneration) return;
      _emoteCooldownTimer?.cancel();
      if (state case final TableActive table when table.mode == .online) {
        emit(
          table.copyWith(
            emoteCoolingDown: false,
            errorBanner: 'Your reaction was not sent: $error',
            isErrorBrief: true,
          ),
        );
      }
    }
  }

  /// Asks the opponent of an online match that is over for another one. The
  /// answer of the server is in [TableActive.rematch].
  Future<void> askForRematch() async {
    final current = state;
    final repository = _onlineRepository;
    if (current is! TableActive ||
        current.rematch == null ||
        current.reconnecting ||
        repository == null) {
      return;
    }
    final generation = _reconnectGeneration;
    try {
      await repository.send(const AskForRematchMessage());
      // Repository implementations may throw platform-specific transport errors.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      if (isClosed || generation != _reconnectGeneration) return;
      if (state case final TableActive table) {
        emit(table.copyWith(errorBanner: 'You did not ask: $error'));
      }
    }
  }

  /// Asks the server what the viewer of an online match could do now, after
  /// action [sequence]. Everybody at the table sees that they did.
  ///
  /// `null` if they have nothing to choose, and for a question that is off: the
  /// connection is lost, the player left, or they asked again. Fails if there is
  /// no advice.
  Future<CoachAdvice?> askOnlineCoach(int sequence) async {
    final repository = _onlineRepository;
    if (repository == null) {
      throw StateError('There is no server to ask.');
    }
    _dropCoachQuestion();
    final answer = Completer<CoachAdvice?>();
    final question = _coachQuestion = (sequence: sequence, answer: answer);
    try {
      // It fails while nobody listens if the connection is lost meanwhile.
      answer.future.ignore();
      await repository.send(AskCoachMessage(sequence: sequence));
      return await answer.future.timeout(coachPatience);
    } finally {
      if (_coachQuestion == question) _coachQuestion = null;
    }
  }

  /// Where the viewer sits in an online match whose server takes looks. `null`
  /// at every other table, and without a connection.
  PlayerSeat? get _lookSeat => _lookTable?.projectedState.viewer.seat;
  TableActive? get _lookTable => switch (state) {
    final TableActive table
        when table.mode == .online &&
            !isClosed &&
            _looks != null &&
            !_reconnecting =>
      table,
    _ => null,
  };

  void _updateLooks() {
    _tellLook();
    _fetchPictures();
  }

  /// Tells everybody at the table of an online match how the side of the player
  /// looks, unless they know. An older server cannot take it. A picture of their
  /// own is told once the server has it.
  void _tellLook() {
    final repository = _onlineRepository;
    final looks = _playerLooks;
    final table = _lookTable?.projectedState;
    final seat = table?.viewer.seat;
    if (repository == null || looks == null || table == null || seat == null) {
      return;
    }
    if (_toldLook == null) {
      // What it still has from before the connection was lost. Only now: later,
      // it can be from another window of the player, and the two would go on
      // correcting each other.
      for (final kind in MatchPictureKind.values) {
        if (_looks?[seat]?.pictureOf(kind) case final picture?) {
          _givenPictures[kind] = picture.id;
        }
      }
    }
    final shown = looks.shownToOthers(table.boardOf(seat).leader.cardId);
    final look = shown.withPictures((kind, id) => _givenPictures[kind] == id);
    if (look != _toldLook) {
      _toldLook = look;
      // Without a connection, the next one says it.
      repository.send(SetMatchLookMessage(look: look)).ignore();
    }
    for (final kind in MatchPictureKind.values) {
      if (shown.pictureOf(kind) case final picture?
          when _givenPictures[kind] != picture.id &&
              (_giveTries[picture.id] ?? 0) < _maxPictureTries) {
        unawaited(_givePicture(kind, picture.id));
        return; // One after another.
      }
    }
  }

  Future<void> _givePicture(MatchPictureKind kind, String id) async {
    final pictures = _matchPictures;
    final matchId = _activeMatchId;
    if (pictures == null || matchId == null || _isGivingPicture) return;
    _isGivingPicture = true;
    final connection = _givenPictures;
    var result = GivenPicture.failed;
    try {
      final file = await _playerLooks?.fileForOthers(id, kind);
      result = file == null
          ? .refused
          : await pictures.give(matchId, kind, id, file);
    } on Exception {
      // Then it stays with a plain side.
    } finally {
      _isGivingPicture = false;
    }
    // Another connection can have another server, and begins anew.
    if (identical(connection, _givenPictures)) {
      switch (result) {
        case .given:
          _givenPictures[kind] = id;
          _giveTries.remove(id);
        case .refused:
          _giveTries[id] = _maxPictureTries;
        case .failed:
          _giveTries.update(id, (tries) => tries + 1, ifAbsent: () => 1);
          // The next move tries again, and not at once.
          return;
      }
    }
    _tellLook();
  }

  /// Another window of the player can have put its picture in the place of one
  /// that this one gave. Then the server leaves it out of the look, and gets it
  /// once more.
  void _checkGivenPictures() {
    final told = _toldLook;
    final seat = _lookSeat;
    final own = _looks?[seat];
    if (told == null || own == null || own == told) return;
    // Another look is that of the other window, which counts.
    if (own != told.withPictures((kind, id) => own.pictureOf(kind)?.id == id)) {
      return;
    }
    for (final kind in MatchPictureKind.values) {
      if (told.pictureOf(kind) case final picture?
          when own.pictureOf(kind) == null && _lostPictures.add(picture.id)) {
        _givenPictures.remove(kind);
      }
    }
  }

  /// Gets the pictures of the others at the table, if the player wants to see
  /// them.
  void _fetchPictures() {
    final looks = _looks;
    final table = state;
    if (looks == null ||
        table is! TableActive ||
        table.mode != .online ||
        !(_playerLooks?.look.showsOthersPictures ?? true)) {
      return;
    }
    for (final MapEntry(key: seat, value: look) in looks.entries) {
      if (seat == table.projectedState.viewer.seat) continue;
      for (final kind in MatchPictureKind.values) {
        if (look.pictureOf(kind) case final picture?
            when !_lookPictures.containsKey(lookPictureKey(seat, picture.id))) {
          unawaited(_fetchPicture(seat, kind, picture.id));
        }
      }
    }
  }

  Future<void> _fetchPicture(
    PlayerSeat seat,
    MatchPictureKind kind,
    String id,
  ) async {
    final pictures = _matchPictures;
    final matchId = _activeMatchId;
    final key = lookPictureKey(seat, id);
    final tries = _pictureTries;
    final before = tries[key] ?? 0;
    // Each move asks again for one that did not come, but not forever.
    if (pictures == null ||
        matchId == null ||
        before >= _maxPictureTries ||
        !_comingPictures.add(key)) {
      return;
    }
    tries[key] = before + 1;
    final generation = _reconnectGeneration;
    Uint8List? file;
    try {
      file = await pictures.fetch(matchId, seat, kind, id);
    } on Exception {
      // The side stays plain.
    }
    if (isClosed || generation != _reconnectGeneration) return;
    _comingPictures.remove(key);
    if (file == null) return;
    // Those that nobody has any more only take room.
    final used = {
      for (final MapEntry(key: seat, value: look) in {...?_looks}.entries)
        for (final kind in MatchPictureKind.values)
          if (look.pictureOf(kind) case final picture?)
            lookPictureKey(seat, picture.id),
    };
    _lookPictures = {
      for (final MapEntry(:key, :value) in _lookPictures.entries)
        if (used.contains(key)) key: value,
      key: file,
    };
    if (state case final TableActive table when table.mode == .online) {
      emit(table.copyWith(lookPictures: _lookPictures));
    }
  }

  /// Another connection can lead to another server.
  void _forgetToldLook() {
    _looks = _toldLook = null;
    _givenPictures = {};
    _giveTries = {};
    _lostPictures.clear();
    _pictureTries = {};
  }

  /// Whether an online match is connected, or tries to be again.
  bool get isOnline => _activeMatchId != null;

  void _dropCoachQuestion() {
    final question = _coachQuestion;
    _coachQuestion = null;
    question?.answer.complete();
  }

  static MatchEmote? _botAnswerTo(MatchEmote emote) => switch (emote) {
    .hello || .goodLuck || .gg => emote,
    .nicePlay || .wellPlayed => .thanks,
    .thanks || .wow || .thinking || .oops => null,
  };

  void _startEmoteCooldown() {
    if (state case final TableActive table) {
      emit(table.copyWith(emoteCoolingDown: true));
    }
    _emoteCooldownTimer?.cancel();
    _emoteCooldownTimer = Timer(emoteCooldown, () {
      if (state case final TableActive table when !isClosed) {
        emit(table.copyWith(emoteCoolingDown: false));
      }
    });
  }

  /// Shows [emote] of [seat] for a while, instead of their last one.
  void _showEmote(PlayerSeat seat, MatchEmote emote, {int? sentAtMs}) {
    final table = state;
    if (isClosed || table is! TableActive) return;
    _emoteTimers.remove(seat)?.cancel();
    emit(
      table.copyWith(
        emotes: {
          ...table.emotes,
          seat: (
            emote: emote,
            sentAtMs: sentAtMs ?? DateTime.now().millisecondsSinceEpoch,
          ),
        },
      ),
    );
    _emoteTimers[seat] = Timer(emoteDisplayDuration, () => _hideEmote(seat));
  }

  void _hideEmote(PlayerSeat seat) {
    _emoteTimers.remove(seat)?.cancel();
    if (state case final TableActive table when !isClosed) {
      emit(table.copyWith(emotes: {...table.emotes}..remove(seat)));
    }
  }

  /// Hides the reactions of others, or shows them again. The viewer goes on
  /// seeing their own, since the opponent sees them, too.
  void toggleMuteEmotes() {
    final current = state;
    if (current is! TableActive) return;
    _emotesMuted = !current.emotesMuted;
    emit(current.copyWith(emotesMuted: _emotesMuted));
    if (_emotesMuted) {
      PlayerSeat.values
          .where((seat) => seat != current.projectedState.viewer.seat)
          .forEach(_hideEmote);
    }
  }

  /// Dismisses any visible transient error banner.
  void clearErrorBanner() {
    final current = state;
    if (current is TableActive && current.errorBanner != null) {
      emit(current.copyWith(clearErrorBanner: true));
    }
  }

  /// Leaves the online match [matchId], unless the table has another one by now.
  Future<void> leaveOnlineMatch(String matchId) async {
    if (_activeMatchId == matchId) {
      await reset();
    }
  }

  /// Disconnects any active session and returns to [TableIdle].
  Future<void> reset() async {
    _stopSessionTimers();
    final generation = _reconnectGeneration;
    await _disconnectOnline();
    // Another match can have begun while the connection closed.
    if (generation != _reconnectGeneration) return;
    _closeBotThinker();
    _clearLocalMatch();
    if (!isClosed) {
      emit(const TableIdle());
    }
  }

  @override
  Future<void> close() async {
    _playerLooks?.removeListener(_updateLooks);
    _stopSessionTimers();
    _closeBotThinker();
    await _disconnectOnline();
    await super.close();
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
    final played = terms.withChoosers({
      _localSeat,
      if (mode == .bothSides) _localSeat.opponent,
    }, place: true);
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
            if (_isWorthAStep(action)) shown.add(state);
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
  /// like in [_applyLocalPlayerAction], unless it [skipsSteps]. Unless it is to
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
      projectedState: projectGameState(local, _viewerAt(seat)),
      opponentActing: false,
      legalHints: TableLegalHints.fromLegalActions(options),
      errorBanner: options.isEmpty && !local.isGameOver
          ? 'The match cannot go on because of a mistake in the app. '
                'Please report a problem.'
          : null,
    );
  }

  /// Shows the local match as it is now, and lets the player go on.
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
        .goldfish => _chooseGoldfishAction(current, legal),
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

  GameAction _chooseGoldfishAction(GameState state, List<GameAction> legal) {
    final prompt = state.pendingPrompt;
    if (prompt != null) {
      return switch (prompt) {
        ChooseTurnOrderPrompt() => const ChooseTurnOrderAction(goFirst: false),
        MulliganPrompt() => const MulliganAction(keepHand: true),
        LifeTriggerPrompt() => const ResolveLifeTriggerAction(
          activateTrigger: false,
        ),
        ConfirmAbilityPrompt(canRefuse: true) => const ConfirmAbilityAction(
          use: false,
        ),
        ConfirmAbilityPrompt() => const ConfirmAbilityAction(
          use: true,
          index: 0,
        ),
        ChooseOptionPrompt(:final labels) => ChooseOptionAction(
          labels.length - 1,
        ),
        ArrangeCardsPrompt(:final cards) => ArrangeCardsAction(
          top: [for (final card in cards) card.instanceId],
        ),
        SelectFromRevealedPrompt() => const SelectRevealedCardAction(),
        SelectTargetsPrompt(:final minTargets, :final candidateInstanceIds) =>
          SelectTargetsAction(
            targetInstanceIds: minTargets == 0
                ? const []
                : candidateInstanceIds.take(minTargets).toList(),
          ),
      };
    }

    final battle = state.battle;
    if (battle != null) {
      if (battle.step == .block) {
        return const DeclareBlockerAction();
      }
      if (battle.step == .counter) {
        return const PassCounterStepAction();
      }
    }

    for (final action in legal) {
      if (action is EndMainPhaseAction) {
        return action;
      }
    }
    return legal.last;
  }

  // ---------------------------------------------------------------------------
  // Online server message handling
  // ---------------------------------------------------------------------------

  void _handleServerMessage(MatchServerMessage message) {
    if (isClosed) return;
    switch (message) {
      case MatchSnapshotMessage(
        state: final projected,
        :final p1Handle,
        :final p2Handle,
        :final p1Connected,
        :final p2Connected,
        :final turnClock,
        :final allowsCoach,
        :final coachedSeats,
        :final ownDeck,
      ):
        // The table cannot show a card that is missing here.
        if (projected.unknownCards(_catalog).isNotEmpty) {
          _cancelReconnect();
          unawaited(_disconnectOnline());
          emit(
            const TableError(
              'This match has cards that the app did not get from the '
              'server. Open the app again to go on with it.',
            ),
          );
          return;
        }
        // Most snapshots leave it out.
        _onlineDeck = ownDeck ?? _onlineDeck;
        _p1Connected = p1Connected;
        _p2Connected = p2Connected;
        if (p1Connected) _p1ReconnectDeadlineMs = null;
        if (p2Connected) _p2ReconnectDeadlineMs = null;
        final prev = state;
        final before = prev is TableActive && prev.mode == .online
            ? prev
            : null;
        final same =
            before?.projectedState.sequence == projected.sequence &&
                before?.projectedState.matchId == projected.matchId
            ? before
            : null;
        emit(
          TableActive(
            mode: .online,
            projectedState: projected,
            p1Handle: p1Handle,
            p2Handle: p2Handle,
            opponentConnected: _opponentConnectedFor(projected.viewer),
            reconnecting: _reconnecting,
            opponentReconnectDeadlineMs: _opponentReconnectDeadlineFor(
              projected.viewer,
            ),
            turnDeadline: turnClock == null
                ? null
                : (
                    seat: turnClock.seat,
                    deadlineMs: _nowMs() + turnClock.remainingMs,
                  ),
            emotes: before?.emotes ?? const {},
            emotesMuted: _emotesMuted,
            emoteCoolingDown: before?.emoteCoolingDown ?? false,
            rematch: before?.rematch,
            legalHints: TableLegalHints.fromProjectedState(projected, _catalog),
            allowsCoach: allowsCoach,
            coachedSeats: coachedSeats,
            looks: _looks ?? const {},
            lookPictures: _lookPictures,
            // The match has not gone on, for example when the opponent asks the
            // coach, so the player goes on with what they do.
            selectedHandInstanceId: same?.selectedHandInstanceId,
            selectedAttackerInstanceId: same?.selectedAttackerInstanceId,
            attachingEnergy: same?.attachingEnergy ?? false,
          ),
        );
        _updateLooks();
      case CoachAnswerMessage(:final sequence, :final advice, :final failed):
        if (_coachQuestion case (sequence: final asked, :final answer)?
            when asked == sequence) {
          _coachQuestion = null;
          failed
              ? answer.completeError(StateError('The server has no advice.'))
              : answer.complete(advice);
        }
      case MatchActionRejectedMessage(:final message):
        final current = state;
        if (current is TableActive) {
          emit(
            current.copyWith(
              errorBanner: message,
              isErrorBrief: true,
              clearSelectedHand: true,
              clearSelectedAttacker: true,
              attachingEnergy: false,
            ),
          );
        }
      case MatchPresenceMessage(
        :final seat,
        :final connected,
        :final reconnectRemainingMs,
      ):
        final deadlineMs = connected || reconnectRemainingMs == null
            ? null
            : _nowMs() + reconnectRemainingMs;
        if (seat == .p1) {
          _p1Connected = connected;
          _p1ReconnectDeadlineMs = deadlineMs;
        } else {
          _p2Connected = connected;
          _p2ReconnectDeadlineMs = deadlineMs;
        }
        final current = state;
        if (current is TableActive) {
          final deadline = _opponentReconnectDeadlineFor(
            current.projectedState.viewer,
          );
          emit(
            current.copyWith(
              opponentConnected: _opponentConnectedFor(
                current.projectedState.viewer,
              ),
              opponentReconnectDeadlineMs: deadline,
              clearOpponentReconnectDeadline: deadline == null,
            ),
          );
        }
      case MatchPongMessage():
        break;
      case MatchClosedMessage():
        _cancelReconnect();
        unawaited(_disconnectOnline());
        final table = state;
        if (table is! TableActive) {
          emit(const TableError('This match is over.'));
        } else {
          emit(
            table.copyWith(
              reconnecting: false,
              // At the end, everything is said already.
              errorBanner: table.projectedState.isGameOver
                  ? null
                  : '${table.p1Handle} has left the table, so there is nothing '
                        'more to watch.',
            ),
          );
        }
      case MatchLooksMessage(:final looks):
        _looks = looks;
        if (state case final TableActive table when table.mode == .online) {
          emit(table.copyWith(looks: looks));
          _checkGivenPictures();
          _updateLooks();
        }
      case MatchRematchMessage():
        if (state case final TableActive table when table.mode == .online) {
          emit(table.copyWith(rematch: message));
        }
      case MatchEmoteMessage(:final seat, :final emote, :final sentAtMs):
        final current = state;
        if (current is! TableActive) break;
        final isOwn = seat == current.projectedState.viewer.seat;
        // The server counts from when it got the reaction.
        if (isOwn) _startEmoteCooldown();
        if (isOwn || !current.emotesMuted) {
          _showEmote(seat, emote, sentAtMs: sentAtMs);
        }
    }
  }

  Future<void> _onUnexpectedDisconnect(int generation, {Object? error}) async {
    final matchId = _activeMatchId;
    final repository = _onlineRepository;
    if (isClosed ||
        generation != _reconnectGeneration ||
        _reconnecting ||
        !_initialConnectSucceeded ||
        matchId == null ||
        repository == null) {
      return;
    }
    _reconnecting = true;
    _forgetToldLook();
    _dropCoachQuestion();
    final current = state;
    if (current is TableActive && !current.reconnecting) {
      emit(current.copyWith(reconnecting: true));
    }
    for (final delay in _reconnectDelays) {
      await _reconnectDelay(delay);
      if (isClosed || generation != _reconnectGeneration) return;
      try {
        await repository.connect(matchId);
        if (generation != _reconnectGeneration) return;
        if (isClosed) {
          await repository.disconnect();
          return;
        }
        await repository.send(const RequestResyncMessage());
        if (!isClosed && generation == _reconnectGeneration) {
          _reconnecting = false;
        }
        return;
        // Repository implementations may throw platform-specific transport errors.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {}
    }
    if (isClosed || generation != _reconnectGeneration) return;
    _cancelReconnect();
    final afterCancel = _reconnectGeneration;
    await _disconnectOnline();
    if (isClosed || _reconnectGeneration != afterCancel) return;
    final suffix = error == null ? '' : ' ($error)';
    final message =
        'The connection is lost. Go back to the lobby to try again.$suffix';
    final latest = state;
    emit(
      latest is TableActive
          ? latest.copyWith(
              reconnecting: false,
              errorBanner: message,
              clearRematch: true,
            )
          : TableError(message),
    );
  }

  bool _opponentConnectedFor(ViewerRole viewer) => switch (viewer) {
    .p1 => _p2Connected,
    .p2 => _p1Connected,
    .spectator => _p1Connected && _p2Connected,
  };

  int? _opponentReconnectDeadlineFor(ViewerRole viewer) {
    final p1 = _p1Connected ? null : _p1ReconnectDeadlineMs;
    final p2 = _p2Connected ? null : _p2ReconnectDeadlineMs;
    return switch (viewer) {
      .p1 => p2,
      .p2 => p1,
      .spectator => p1 != null && p2 != null ? (p1 < p2 ? p1 : p2) : (p1 ?? p2),
    };
  }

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

  void _stopSessionTimers() {
    _stopBotTurn();
    _cancelReconnect();
    _stopEmoteTimers();
    _stopReplayTimer();
  }

  void _cancelReconnect() {
    _reconnectGeneration++;
    _reconnecting = _initialConnectSucceeded = false;
    _activeMatchId = null;
    _p1ReconnectDeadlineMs = _p2ReconnectDeadlineMs = null;
  }

  void _stopEmoteTimers() {
    _emoteCooldownTimer?.cancel();
    _botEmoteTimer?.cancel();
    for (final timer in _emoteTimers.values) {
      timer.cancel();
    }
    _emoteTimers.clear();
  }

  void _stopOpponentTimer() {
    _opponentTimer?.cancel();
    _opponentTimer = null;
    _nextSteps.clear();
    _isStepDue = false;
    _stepsToWait = 0;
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

  void _stopReplayTimer() {
    _replayTimer?.cancel();
    _replayTimer = null;
    _isHeldByFlag = false;
  }

  /// Whether there is an online match to leave.
  bool get _isConnected => _onlineSubscription != null;

  Future<void> _disconnectOnline() async {
    _dropCoachQuestion();
    await _onlineSubscription?.cancel();
    _onlineSubscription = null;
    await _disconnectSubscription?.cancel();
    _disconnectSubscription = null;
    await _onlineRepository?.disconnect();
  }
}

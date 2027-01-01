part of '../table_cubit.dart';

/// Everything that the table keeps of a match. Each topic of [TableCubit] adds
/// what it does with that.
abstract class _TableSession extends Cubit<TableState> {
  _TableSession({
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

  /// How long the bot or a replay still waits for cards that the last step
  /// revealed.
  Duration _toRead = .zero;

  /// What the page with the table still shows. Without one, it is nothing.
  TableShowing _showing = .nothing;

  /// Whether a page shows how each turn starts. It says with `tableShows` when
  /// that is over.
  bool showsTurnStarts = false;

  /// Nobody plays from the very state with which a turn starts.
  @override
  void emit(TableState state) {
    final before = this.state;
    super.emit(
      showsTurnStarts &&
              before is TableActive &&
              state is TableActive &&
              state.isPlaying &&
              startsTurnBetween(before, state)
          ? state.copyWith(isTurnStarting: true)
          : state,
    );
  }

  /// A step is due, and comes as soon as nothing is shown any more.
  void Function()? _afterShowing;

  /// The turn that the bot thinks about elsewhere, or `null`. Another one means
  /// that nobody waits for the answer any more.
  Object? _botTurn;

  /// The player wants to see only the outcome of [_botTurn].
  bool _skipsSteps = false;
  GameState? _localState;
  GameState? _replayGameState;

  /// The replay that is open, or from which this match goes on.
  OpenReplay? _replay;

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

  ReplaySpeed _replaySpeed = ReplaySpeed();

  /// See `checkpoints`.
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

  void _dropCoachQuestion() {
    final question = _coachQuestion;
    _coachQuestion = null;
    question?.answer.complete();
  }

  void _stopReplayTimer() {
    _replayTimer?.cancel();
    _replayTimer = null;
    _afterShowing = null;
    _toRead = .zero;
    _isHeldByFlag = false;
  }

  /// Whether another [interval] goes by before the next step.
  bool _hasToRead(Duration interval) =>
      interval > .zero && (_toRead -= interval) > .zero;

  /// Does [step] now, or once the table has shown what came before it.
  void _whenShown(void Function() step) =>
      _showing == .nothing ? step() : _afterShowing = step;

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

  // What one topic needs of another that comes after it.
  Future<void> submitAction(GameAction action);
  Future<void> reset();
  void _stopSessionTimers();
  void _updateLooks();
  void _keepLocalMatch(TableMode mode);
  void _showLocalOutcome(TableActive table);
  void _clearLocalMatch();
}

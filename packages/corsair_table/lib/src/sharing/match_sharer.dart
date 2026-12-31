import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket/web_socket.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import 'shared_match_repository.dart';

/// Lets others watch the match on this device that is at [_table], from now on
/// until [dispose]. Its [value] is how many do.
///
/// Whatever goes wrong here is no matter of the match. It tries again by itself.
class MatchSharer extends ValueNotifier<int> {
  /// Shares what [_table] has, which is a match of [mode], or without one
  /// whatever the table says.
  MatchSharer(
    this._table,
    this._repository, {
    this.mode,
    this.cards = const [],
    this.treasures = const {},
    this.pause = const Duration(milliseconds: 250),
    this.silence = const Duration(seconds: 50),
    this.firstRetry = const Duration(seconds: 2),
  }) : super(0) {
    _states = _table.stream.listen((_) => _look());
    _look();
  }

  final TableCubit _table;
  final SharedMatchRepository _repository;

  /// Which kind of match this is, if the table alone does not say it.
  final SharedMatchMode? mode;

  /// The cards of the match that others would not know.
  final List<CardDefinition> cards;

  /// What each player has for the whole match.
  final Map<PlayerSeat, List<Treasure>> treasures;

  /// How long to wait at least between two tables: nobody can follow more, and
  /// each is large.
  final Duration pause;

  /// After so long without a word from the server, the connection is lost.
  final Duration silence;

  /// How long to wait after the first failure. It doubles with each more, up to
  /// a minute.
  final Duration firstRetry;

  final String _id = newSharedMatchId();
  late final StreamSubscription<TableState> _states;
  WebSocket? _socket;
  StreamSubscription<WebSocketEvent>? _events;
  Timer? _silenceTimer;
  Timer? _retryTimer;
  Timer? _pauseTimer;
  int _failures = 0;
  bool _isDisposed = false;

  /// Goes up with each connection, so that late answers to old ones are dropped.
  int _turn = 0;

  /// Whether there is a connection, or it is on its way or tried again.
  bool _isSharing = false;

  /// The match that is shared, as this device calls it.
  String? _matchId;

  /// The same as others know it. The own name of a match can hold its seed.
  String _publicId = '';

  bool _isHidden = false;

  /// Whether nobody sees the page of the match. A browser or a phone can put it
  /// to sleep then, and nobody who comes to watch gets an answer. So the server
  /// gets each table from now on.
  // Nobody asks for it.
  // ignore: avoid_setters_without_getters
  set isHidden(bool isHidden) {
    if (_isDisposed || _isHidden == isHidden) return;
    _isHidden = isHidden;
    if (!isHidden) return;
    // Whoever watches has the table already, unless a change still waits.
    if (value == 0) _sent = null;
    // There may be no time to wait.
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _tell();
  }

  /// Whether the server has the setup of that match.
  bool _isSetUp = false;

  /// What the server has of it.
  ProjectedGameState? _sent;

  /// The match that others may see at the moment. A try or a replay is none.
  TableActive? get _shown => switch (_table.state) {
    final TableActive table when table.mode.isLocal && !table.isTry => table,
    _ => null,
  };

  void _look() {
    if (_isDisposed) return;
    if (_shown == null) {
      if (_isSharing) _stop();
    } else if (!_isSharing) {
      _isSharing = true;
      _failures = 0;
      unawaited(_open());
    } else {
      _tell();
    }
  }

  Future<void> _open() async {
    final turn = ++_turn;
    WebSocket? socket;
    try {
      final opening = _repository.openShare(_id);
      // One that comes too late is closed again.
      unawaited(
        opening.then<void>((late) {
          if (turn != _turn) unawaited(_close(late));
        }, onError: (Object _) {}),
      );
      socket = await opening.timeout(silence);
      // The browser and the server's own library throw different things.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {}
    if (turn != _turn) return;
    if (socket == null) {
      _lose();
      return;
    }
    _socket = socket;
    _listenForSilence();
    _events = socket.events.listen(
      (event) {
        if (turn != _turn) return;
        switch (event) {
          case TextDataReceived(:final text):
            _listenForSilence();
            if (_watchersIn(text) case final count?) _onWatchers(count);
          case CloseReceived():
            _lose();
          case BinaryDataReceived():
            break;
        }
      },
      onError: (Object _) {
        if (turn == _turn) _lose();
      },
      onDone: () {
        if (turn == _turn) _lose();
      },
    );
    _tell();
  }

  static int? _watchersIn(String text) {
    try {
      return WatchersMessage.fromJson(jsonDecode(text) as Map<String, Object?>)
          .count;
      // An answer that this version does not know, which can fail in many ways.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  void _onWatchers(int count) {
    _failures = 0;
    final isFirst = value == 0 && count > 0;
    value = count;
    if (isFirst) {
      // Only how far the match is was sent until now.
      _sent = null;
      _tell();
    }
  }

  /// Sends what has changed, but not more often than each [pause].
  void _tell() {
    final table = _shown;
    if (_socket == null || table == null || _pauseTimer != null) return;
    final state = table.projectedState;
    if (_matchId != state.matchId) {
      _matchId = state.matchId;
      _publicId = newSharedMatchId();
      _isSetUp = false;
    }
    if (!_isSetUp) {
      _isSetUp = true;
      _sent = null;
      _send(
        ShareSetupMessage(
          SharedMatchSetup(
            matchId: _publicId,
            mode: mode ?? _modeOf(table.mode),
            opponentHandle: _shortened(table.p2Handle),
            cards: cards,
            treasures: treasures,
          ),
        ),
      );
    }
    if (identical(_sent, state)) return;
    _sent = state;
    _send(
      value > 0 || _isHidden
          ? ShareTableMessage(state.overTheShoulder(matchId: _publicId))
          : ShareProgressMessage(state.sequence),
    );
    _pauseTimer = Timer(pause, () {
      _pauseTimer = null;
      _tell();
    });
  }

  static SharedMatchMode _modeOf(TableMode mode) => switch (mode) {
    .goldfish => .goldfish,
    .bothSides => .bothSides,
    .soloBot || .online || .replay => .solo,
  };

  static String _shortened(String handle) {
    final name = handle.trim();
    return name.isEmpty
        ? '?'
        : name.length > SharedMatchSetup.maxHandleLength
        ? name.substring(0, SharedMatchSetup.maxHandleLength)
        : name;
  }

  void _send(ShareMessage message) {
    try {
      _socket?.sendText(jsonEncode(message.toJson()));
      // The browser and the server's own library throw different things.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      // It is closed, which arrives as an event of its own.
    }
  }

  void _listenForSilence() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(silence, _lose);
  }

  void _lose() {
    _drop();
    final wait = firstRetry * (1 << _failures.clamp(0, 5));
    _failures++;
    _retryTimer = Timer(
      wait > const Duration(minutes: 1) ? const Duration(minutes: 1) : wait,
      () => unawaited(_open()),
    );
  }

  void _stop() {
    _send(const ShareEndMessage());
    _isSharing = false;
    _drop();
  }

  void _drop() {
    _turn++;
    _silenceTimer?.cancel();
    _retryTimer?.cancel();
    _pauseTimer?.cancel();
    _pauseTimer = null;
    unawaited(_events?.cancel());
    _events = null;
    if (_socket case final socket?) unawaited(_close(socket));
    _socket = null;
    _isSetUp = false;
    _sent = null;
    if (!_isDisposed) value = 0;
  }

  static Future<void> _close(WebSocket socket) async {
    try {
      await socket.close();
      // It can be closed already.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {}
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_states.cancel());
    if (_isSharing) _stop();
    super.dispose();
  }
}

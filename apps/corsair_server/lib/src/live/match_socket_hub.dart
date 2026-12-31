import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:web_socket/web_socket.dart'
    show BinaryDataReceived, TextDataReceived, WebSocketEvent;

import '../matches/match_repository.dart';
import '../matches/match_service.dart';
import '../matches/turn_clock.dart';
import 'coach_desk.dart';
import 'inbound_limits.dart';
import 'picture_size.dart';

/// Manages authenticated per-match WebSocket connections, seat-projected
/// snapshots, action dispatch, presence updates, disconnect grace timers, and
/// the time that players have for their moves.
class MatchSocketHub(
  final MatchService _matches, {

  /// Without it, nobody gets advice.
  final CoachDesk? _coach,
  final Duration disconnectGrace = const Duration(seconds: 90),

  /// How long each player may think in a turn. Without it, as long as they want.
  final Duration? turnLimit = const Duration(minutes: 4),

  /// How long to wait after a failure before ending a match again.
  final Duration retryDelay = const Duration(seconds: 5),
  final Duration emoteCooldown = MatchEmote.cooldown,
  final int maxInboundBytes = 16 * 1024,
  final int maxMessagesPerWindow = 60,
  final Duration rateLimitWindow = const Duration(seconds: 5),

  /// How often an open connection has to show that its session still counts, so
  /// that somebody who was removed does not go on until the match ends.
  final Duration sessionCheck = const Duration(seconds: 30),
  final DateTime Function() clock = DateTime.now,
}) {
  final Map<String, _MatchRoom> _rooms = {};

  /// How many pictures each account can give and get in a minute.
  late final RateLimiter _given = RateLimiter(maxRequests: 30, clock: clock);
  late final RateLimiter _fetched = RateLimiter(maxRequests: 120, clock: clock);

  static ApiError get _tooManyPictures =>
      ApiError(code: .rateLimited, message: 'Too many pictures.');

  /// Registers `GET /api/v1/matches/:matchId/ws` and the pictures of the players
  /// on [app], and the way to give up a match from outside, which those at the
  /// table have to hear of.
  void register(RelicApp app, AuthService auth) {
    final anyone = SessionAuthenticator.anyone(auth);
    app
      ..handleAs(
        giveUpMatch,
        anyone,
        (_, current, body) => _giveUp(body.matchId, current.details.accountId),
      )
      ..handleAs(
        setMatchPicture,
        anyone,
        // The file is a third longer as text.
        maxBodyBytes: MatchPictureKind.mat.maxBytes * 4 ~/ 3 + 1024,
        (_, current, body) => _setPicture(current.details.accountId, body),
      )
      ..handleAs(
        getMatchPicture,
        anyone,
        (_, current, body) => _getPicture(current.details.accountId, body),
      )
      ..serveSocket(
        '/api/v1/matches/:matchId/ws',
        SessionAuthenticator.anyone(auth),
        (request, session) async {
          final matchId = request.rawPathParameters[#matchId];
          if (matchId == null || matchId.isEmpty) {
            return jsonError(400, 'badRequest', 'Missing matchId.');
          }

          final match = await _matches.loadMatch(matchId);
          if (match == null) {
            return jsonError(404, 'notFound', 'Match not found.');
          }

          final accountId = session.details.accountId;
          final viewer = match.viewerFor(accountId);
          if (viewer == null) {
            return jsonError(
              403,
              'forbidden',
              'Spectators are not allowed in this match.',
            );
          }

          return WebSocketUpgrade(
            (socket) => _onConnect(
              match: match,
              accountId: accountId,
              viewer: viewer,
              socket: socket,
              isSignedIn: () => auth.isStillOpen(session),
            ),
          );
        },
      );
  }

  Future<ApiResult<EmptyPayload>> _giveUp(
    String matchId,
    String accountId,
  ) async {
    final result = await _matches.giveUp(
      matchId: matchId,
      accountId: accountId,
    );
    switch (result) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        if ((value, _rooms[matchId]) case (final match?, final room?)) {
          room.cancelAllTimers();
          _broadcastSnapshots(match, room);
          _announceRematch(match, room);
          _dropIfEmpty(matchId, room);
        }
        return const Ok(EmptyPayload());
    }
  }

  /// Lets [accountId] give up their match, and tells those at the table.
  Future<ApiResult<EmptyPayload>> giveUp(String matchId, String accountId) =>
      _giveUp(matchId, accountId);

  /// Ends the matches whose time is over, or begins their last turns.
  Future<void> enforceTime() async {
    for (final matchId in await _matches.listTimed()) {
      final atTable = _matches.cachedMatch(matchId);
      ActiveMatch? changed;
      try {
        changed = await _matches.enforceTime(matchId);
      } on Object catch (e) {
        // The next one still gets its turn. This one may be over all the same.
        stderr.writeln('match_time($matchId): ${e.runtimeType}');
        if (atTable != null && atTable.state.isGameOver) {
          changed = atTable;
        }
      }
      final room = _rooms[matchId];
      if (changed == null || room == null) {
        continue;
      }
      if (changed.state.isGameOver) {
        room.cancelAllTimers();
      }
      _broadcastSnapshots(changed, room);
      _dropIfEmpty(matchId, room);
    }
  }

  static ApiError get _noPicture =>
      ApiError(code: .notFound, message: 'Picture not found.');

  /// The table of [matchId], and what [accountId] is there. `null` if nobody is
  /// at it, or if they may not see it.
  Future<({_MatchRoom room, ViewerRole viewer, bool isOver})?> _tableOf(
    String matchId,
    String accountId,
  ) async {
    // Somebody is at the table, so the match exists.
    if (!_rooms.containsKey(matchId)) return null;
    final match = await _matches.loadMatch(matchId);
    final viewer = match?.viewerFor(accountId);
    final room = _rooms[matchId];
    return match == null || viewer == null || room == null
        ? null
        : (room: room, viewer: viewer, isOver: match.state.isGameOver);
  }

  Future<ApiResult<EmptyPayload>> _setPicture(
    String accountId,
    SetMatchPictureRequest request,
  ) async {
    if (!_given.allowKey(accountId)) return Err(_tooManyPictures);
    final SetMatchPictureRequest(:matchId, :kind, :id, :file) = request;
    final table = await _tableOf(matchId, accountId);
    final seat = table?.viewer.seat;
    if (table == null ||
        seat == null ||
        table.isOver ||
        !table.room.isSeatConnected(seat)) {
      return Err(
        ApiError(code: .notFound, message: 'You are not at this table.'),
      );
    }
    final size = pictureSize(file);
    if (file.length > kind.maxBytes ||
        size == null ||
        size.width < 1 ||
        size.height < 1 ||
        size.width > MatchPictureKind.maxSide ||
        size.height > MatchPictureKind.maxSide) {
      return Err(
        ApiError(
          code: .badRequest,
          message: 'This is no picture that can be shown at the table.',
        ),
      );
    }
    // A match can be given up from outside while somebody still looks at it. So
    // only the newest table keeps pictures of a player, or they would add up.
    for (final room in _rooms.values) {
      if (room == table.room) continue;
      room.pictures.removeWhere((_, picture) => picture.owner == accountId);
    }
    table.room.pictures[(seat, kind)] = (id: id, file: file, owner: accountId);
    return const Ok(EmptyPayload());
  }

  Future<ApiResult<MatchPictureResponse>> _getPicture(
    String accountId,
    GetMatchPictureRequest request,
  ) async {
    if (!_fetched.allowKey(accountId)) return Err(_tooManyPictures);
    final GetMatchPictureRequest(:matchId, :seat, :kind, :id) = request;
    final table = await _tableOf(matchId, accountId);
    final picture = table?.room.pictures[(seat, kind)];
    return picture == null || picture.id != id
        ? Err(_noPicture)
        : Ok(MatchPictureResponse(file: picture.file));
  }

  Future<void> _checkSession(
    _ConnectedPeer peer,
    Future<bool> Function() isSignedIn,
  ) async {
    try {
      if (!await isSignedIn()) {
        await peer.socket.tryClose(4401, 'Signed out.');
      }
    } on Object catch (e) {
      // The database may be away for a moment. The next check decides.
      stderr.writeln('match_ws_session: ${e.runtimeType}');
    }
  }

  void _onConnect({
    required ActiveMatch match,
    required String accountId,
    required ViewerRole viewer,
    required RelicWebSocket socket,
    required Future<bool> Function() isSignedIn,
  }) {
    socket.pingInterval = LiveEvent.heartbeatInterval;
    final room = _rooms.putIfAbsent(match.meta.id, () => _MatchRoom(turnLimit));
    final peer = _ConnectedPeer(
      accountId: accountId,
      viewer: viewer,
      socket: socket,
    );
    room.peers.add(peer);
    final check = Timer.periodic(
      sessionCheck,
      (_) => unawaited(_checkSession(peer, isSignedIn)),
    );
    unawaited(socket.done.whenComplete(check.cancel));

    if (viewer.seat case final seat?) {
      room.cancelGraceTimer(seat);
      // It goes on while a player is away, or they could stall by leaving.
      if (room.clock?.seat == null) {
        _runClock(match, room);
        // Those who only watch were here before it started.
        for (final other in room.peers) {
          if (other != peer) {
            _send(other, _snapshotFor(match, room, other.viewer));
          }
        }
      }
      _broadcast(
        room,
        MatchPresenceMessage(seat: seat, connected: true),
        exclude: peer,
      );
    }

    _send(peer, MatchLooksMessage(looks: room.looks));
    _send(peer, _snapshotFor(match, room, viewer, withDeck: true));
    for (final seat in PlayerSeat.values) {
      if (room.graceLeft(seat, clock().toUtc()) case final left?) {
        _send(peer, _awayFor(seat, left));
      }
    }
    if (viewer.seat != null && match.state.isGameOver) {
      unawaited(_onReturnAfterEnd(match, room));
    }
    unawaited(_readLoop(match, room, peer));
  }

  Future<void> _readLoop(
    ActiveMatch match,
    _MatchRoom room,
    _ConnectedPeer peer,
  ) async {
    try {
      await for (final event in peer.socket.events) {
        await _handleEvent(match, room, peer, event);
      }
    } on Object catch (e) {
      stderr.writeln('match_ws_read(${match.meta.id}): ${e.runtimeType}');
    } finally {
      _onDisconnect(match, room, peer);
    }
  }

  Future<void> _handleEvent(
    ActiveMatch match,
    _MatchRoom room,
    _ConnectedPeer peer,
    WebSocketEvent event,
  ) async {
    if (event is! TextDataReceived && event is! BinaryDataReceived) {
      return;
    }
    final now = clock().toUtc();
    if (!peer.messages.allows(now, maxMessagesPerWindow, rateLimitWindow)) {
      if (!peer.rateLimitNotified) {
        peer.rateLimitNotified = true;
        _send(
          peer,
          MatchActionRejectedMessage(
            code: .invalidPromptResponse,
            message: 'Rate limit exceeded. Slow down.',
            currentSequence: match.state.sequence,
          ),
        );
      }
      return;
    }
    peer.rateLimitNotified = false;

    if (event is! TextDataReceived) {
      return;
    }
    if (exceedsUtf8Bytes(event.text, maxInboundBytes)) {
      _send(
        peer,
        MatchActionRejectedMessage(
          code: .invalidPromptResponse,
          message: 'Message exceeds maximum allowed size.',
          currentSequence: match.state.sequence,
        ),
      );
      return;
    }
    final MatchClientMessage message;
    try {
      final decoded = jsonDecode(event.text);
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('Expected JSON object.');
      }
      message = MatchClientMessage.fromJson(decoded);
    } on FormatException {
      _send(
        peer,
        MatchActionRejectedMessage(
          code: .invalidPromptResponse,
          message: 'Invalid message JSON.',
          currentSequence: match.state.sequence,
        ),
      );
      return;
      // Protocol decoders report malformed payloads as ArgumentError or TypeError.
      // ignore: avoid_catching_errors
    } on Error {
      _send(
        peer,
        MatchActionRejectedMessage(
          code: .invalidPromptResponse,
          message: 'Invalid match message.',
          currentSequence: match.state.sequence,
        ),
      );
      return;
    }

    switch (message) {
      case PingMatchMessage():
        _send(peer, const MatchPongMessage());
      case RequestResyncMessage():
        final latest = await _matches.loadMatch(match.meta.id) ?? match;
        _send(peer, _snapshotFor(latest, room, peer.viewer, withDeck: true));
        if (latest.state.isGameOver) {
          _announceRematch(latest, room);
        }
      case SendEmoteMessage(:final emote):
        final seat = peer.viewer.seat;
        if (seat == null || !room.allowEmote(seat, now, emoteCooldown)) {
          return;
        }
        _broadcast(
          room,
          MatchEmoteMessage(
            seat: seat,
            emote: emote,
            sentAtMs: now.millisecondsSinceEpoch,
          ),
        );
      case SetMatchLookMessage(look: final told):
        final seat = peer.viewer.seat;
        if (seat == null) {
          return;
        }
        // Nobody is sent for a picture that is not here.
        final look = told.withPictures(
          (kind, id) => room.pictures[(seat, kind)]?.id == id,
        );
        if (room.looks[seat] == look) {
          return;
        }
        room.looks[seat] = look;
        _broadcast(room, MatchLooksMessage(looks: room.looks));
      case AskForRematchMessage():
        await _onRematchAsked(match, room, peer);
      case AskCoachMessage(:final sequence):
        // The player can go on meanwhile.
        unawaited(_onCoachAsked(match, room, peer, sequence));
      case SubmitMatchActionMessage(:final expectedSequence, :final action):
        if (peer.viewer == .spectator) {
          _send(
            peer,
            MatchActionRejectedMessage(
              code: .notYourTurn,
              message: 'Spectators cannot submit match actions.',
              currentSequence: match.state.sequence,
            ),
          );
          return;
        }
        final outcome = await _matches.submitAction(
          matchId: match.meta.id,
          accountId: peer.accountId,
          expectedSequence: expectedSequence,
          action: action,
        );
        switch (outcome) {
          case MatchActionRejected(:final message):
            _send(peer, message);
          case MatchActionAccepted(match: final updated):
            if (updated.state.isGameOver) {
              room.cancelAllTimers();
            } else {
              _runClock(updated, room);
            }
            _broadcastSnapshots(updated, room);
            if (updated.state.isGameOver) {
              _announceRematch(updated, room);
            }
        }
    }
  }

  bool _allowsCoach(ActiveMatch match) =>
      _coach != null && match.meta.allowCoach;

  Future<void> _onCoachAsked(
    ActiveMatch match,
    _MatchRoom room,
    _ConnectedPeer peer,
    int sequence,
  ) async {
    final seat = peer.viewer.seat;
    final coach = _coach;
    final state = match.state;
    if (seat == null ||
        coach == null ||
        !_allowsCoach(match) ||
        state.isGameOver ||
        state.sequence != sequence) {
      _send(peer, CoachAnswerMessage(sequence: sequence, failed: true));
      return;
    }
    if (state.waitsFor != seat) {
      _send(peer, CoachAnswerMessage(sequence: sequence));
      return;
    }
    // However often the player asks about a choice, and from however many
    // windows, the bot thinks about it once.
    final open = room.advice;
    final asked = open != null && open.$1 == sequence
        ? open
        : room.advice = (sequence, _advise(match, room, coach, state, seat));
    CoachAnswerMessage answer;
    try {
      answer = CoachAnswerMessage(sequence: sequence, advice: await asked.$2);
    } on Object catch (e) {
      // The next question can try again.
      if (identical(room.advice, asked)) {
        room.advice = null;
        if (match.state.sequence == sequence) {
          stderr.writeln('match_ws_coach(${match.meta.id}): $e');
        }
      }
      answer = CoachAnswerMessage(sequence: sequence, failed: true);
    }
    _send(peer, answer);
  }

  Future<CoachAdvice?> _advise(
    ActiveMatch match,
    _MatchRoom room,
    CoachDesk coach,
    GameState state,
    PlayerSeat seat,
  ) async {
    if (await _matches.markCoached(match, seat)) {
      // Everybody sees it before the player can use the advice.
      _broadcastSnapshots(match, room);
    }
    return await coach.advise(
      state,
      seat,
      isWanted: () =>
          room.isSeatConnected(seat) && match.state.sequence == state.sequence,
    );
  }

  /// Somebody came to a match that is over. The connection can have been lost
  /// just as the next one started, and then they still find it.
  Future<void> _onReturnAfterEnd(ActiveMatch match, _MatchRoom room) async {
    try {
      final found = await _matches.findRematch(match);
      // One can have started meanwhile.
      room.nextMatchId ??= found;
    } on Object catch (e) {
      stderr.writeln('match_ws_rematch(${match.meta.id}): ${e.runtimeType}');
    }
    _announceRematch(match, room);
  }

  Future<void> _onRematchAsked(
    ActiveMatch match,
    _MatchRoom room,
    _ConnectedPeer peer,
  ) async {
    final seat = peer.viewer.seat;
    // One that has left meanwhile does not wait for an answer.
    if (seat == null ||
        !_allowsRematch(match) ||
        !match.state.isGameOver ||
        !room.peers.contains(peer)) {
      return;
    }
    if (!room.startsRematch && room.nextMatchId == null) {
      room
        ..rematchProblem = null
        ..rematchAskedBy.add(seat);
    }
    if (room.startsRematch ||
        room.nextMatchId != null ||
        room.rematchAskedBy.length < PlayerSeat.values.length) {
      _announceRematch(match, room);
      return;
    }
    room.startsRematch = true;
    try {
      switch (await _matches.startRematch(match)) {
        case Ok(:final value):
          room.nextMatchId = value;
        case Err(:final error):
          room.rematchProblem = error.message;
      }
    } on Object catch (e) {
      stderr.writeln('match_ws_rematch(${match.meta.id}): ${e.runtimeType}');
      room.rematchProblem = 'The rematch did not start. Try again.';
    } finally {
      room
        ..startsRematch = false
        ..rematchAskedBy.clear();
    }
    _announceRematch(match, room);
  }

  /// In the arena and in tournaments, both go on against others.
  bool _allowsRematch(ActiveMatch match) =>
      !const {'arena', 'tournament'}.contains(match.meta.mode);

  /// Tells both players whether there will be another match.
  void _announceRematch(ActiveMatch match, _MatchRoom room) {
    if (!_allowsRematch(match)) {
      return;
    }
    for (final peer in room.peers.toList()) {
      if (peer.viewer.seat case final seat?) {
        _send(
          peer,
          MatchRematchMessage(
            asked: room.rematchAskedBy.contains(seat),
            opponentAsked: room.rematchAskedBy.contains(seat.opponent),
            opponentHere: room.isSeatConnected(seat.opponent),
            wasRated: match.meta.mode != 'room',
            nextMatchId: room.nextMatchId,
            problem: room.rematchProblem,
          ),
        );
      }
    }
  }

  void _onDisconnect(ActiveMatch match, _MatchRoom room, _ConnectedPeer peer) {
    if (!room.peers.remove(peer)) {
      return;
    }

    final current = _matches.cachedMatch(match.meta.id) ?? match;
    if (peer.viewer.seat case final seat?) {
      if (!room.isSeatConnected(seat) && current.state.isGameOver) {
        // Nobody is taken into a match that they no longer wait for.
        room.rematchAskedBy.remove(seat);
        _announceRematch(current, room);
      } else if (!room.isSeatConnected(seat)) {
        _broadcast(room, _awayFor(seat, disconnectGrace));
        room.startGraceTimer(
          seat,
          disconnectGrace,
          clock().toUtc(),
          () => unawaited(_onGraceExpired(match.meta.id, seat)),
        );
      }
    }

    _dropIfEmpty(match.meta.id, room);
  }

  static MatchPresenceMessage _awayFor(PlayerSeat seat, Duration left) =>
      MatchPresenceMessage(
        seat: seat,
        connected: false,
        reconnectRemainingMs: left.inMilliseconds,
      );

  void _dropIfEmpty(String matchId, _MatchRoom room) {
    if (room.isEmpty) {
      room.cancelAllTimers();
      // A new one may have taken its place.
      if (identical(_rooms[matchId], room)) {
        _rooms.remove(matchId);
      }
    }
  }

  /// Lets the time run of the player whose move it now is.
  void _runClock(ActiveMatch match, _MatchRoom room) {
    final clock = room.clock;
    if (clock == null) {
      return;
    }
    final now = this.clock().toUtc();
    clock.follow(match.state, now);
    if (clock.seat case final seat?) {
      final sequence = match.state.sequence;
      room.startClockTimer(
        clock.leftAt(now),
        () => unawaited(_onTimeUp(match, room, seat, sequence)),
      );
    }
  }

  Future<void> _onTimeUp(
    ActiveMatch match,
    _MatchRoom room,
    PlayerSeat seat,
    int sequence,
  ) async {
    final matchId = match.meta.id;
    try {
      final updated = await _matches.forfeitOutOfTime(
        matchId,
        seat,
        sequence: sequence,
      );
      // A move that came just in time starts the clock again by itself.
      if (updated == null) {
        return;
      }
    } on Object catch (e) {
      stderr.writeln('match_ws_clock($matchId): ${e.runtimeType}');
      if (!match.state.isGameOver) {
        if (_rooms[matchId] == room) {
          room.startClockTimer(
            retryDelay,
            () => unawaited(_onTimeUp(match, room, seat, sequence)),
          );
        }
        return;
      }
    }
    room.cancelAllTimers();
    _broadcastSnapshots(match, room);
    _announceRematch(match, room);
    _dropIfEmpty(matchId, room);
  }

  Future<void> _onGraceExpired(String matchId, PlayerSeat seat) async {
    final room = _rooms[matchId];
    if (room != null && room.isSeatConnected(seat)) {
      return;
    }
    room?.cancelGraceTimer(seat);
    try {
      final updated = await _matches.forfeitDisconnected(matchId, seat);
      if (updated != null && room != null) {
        room.cancelAllTimers();
        _broadcastSnapshots(updated, room);
        _announceRematch(updated, room);
      }
    } on Object catch (e) {
      stderr.writeln('match_ws_grace($matchId): ${e.runtimeType}');
    } finally {
      if (room != null) {
        _dropIfEmpty(matchId, room);
      }
    }
  }

  MatchSnapshotMessage _snapshotFor(
    ActiveMatch match,
    _MatchRoom room,
    ViewerRole viewer, {
    bool withDeck = false,
  }) => MatchSnapshotMessage(
    state: projectGameState(match.state, viewer),
    p1Handle: match.p1Handle,
    p2Handle: match.p2Handle,
    p1Connected: room.isSeatConnected(.p1),
    p2Connected: room.isSeatConnected(.p2),
    turnClock: switch (room.clock) {
      TurnClock(:final seat?, :final leftAt) when !match.state.isGameOver =>
        TurnClockDto(
          seat: seat,
          remainingMs: leftAt(clock().toUtc()).inMilliseconds,
        ),
      _ => null,
    },
    gameClock: switch (match.meta) {
      MatchRow(:final endsAt?, :final lastTurn) when !match.state.isGameOver =>
        GameClockDto(
          remainingMs: math.max(
            0,
            (lastTurn == null
                    ? endsAt
                    : endsAt.add(TournamentRules.lastTurnsTime))
                .difference(clock().toUtc())
                .inMilliseconds,
          ),
          lastTurn: lastTurn,
        ),
      _ => null,
    },
    allowsCoach: _allowsCoach(match),
    coachedSeats: match.meta.coachedSeats,
    ownDeck: withDeck
        ? switch (viewer.seat) {
            .p1 => match.meta.p1Deck,
            .p2 => match.meta.p2Deck,
            null => null,
          }
        : null,
  );

  void _broadcastSnapshots(ActiveMatch match, _MatchRoom room) {
    for (final peer in room.peers.toList()) {
      _send(peer, _snapshotFor(match, room, peer.viewer));
    }
  }

  void _broadcast(
    _MatchRoom room,
    MatchServerMessage message, {
    _ConnectedPeer? exclude,
  }) {
    final encoded = jsonEncode(message.toJson());
    for (final peer in room.peers.toList()) {
      if (identical(peer, exclude)) {
        continue;
      }
      _sendRaw(peer, encoded);
    }
  }

  void _send(_ConnectedPeer peer, MatchServerMessage message) =>
      _sendRaw(peer, jsonEncode(message.toJson()));

  void _sendRaw(_ConnectedPeer peer, String encoded) {
    try {
      peer.socket.trySendText(encoded);
    } on Exception {
      // Closed socket cleanup runs when the event stream ends.
    }
  }

  /// Cancels all timers and closes every active match socket.
  Future<void> close() async {
    final rooms = _rooms.values.toList();
    _rooms.clear();
    for (final room in rooms) {
      room.cancelAllTimers();
      for (final peer in room.peers.toList()) {
        await peer.socket.tryClose(1001, 'Server shutting down.');
      }
      room.peers.clear();
    }
  }
}

final class _ConnectedPeer {
  _ConnectedPeer({
    required this.accountId,
    required this.viewer,
    required this.socket,
  });

  final String accountId;
  final ViewerRole viewer;
  final RelicWebSocket socket;
  final messages = MessageWindow();
  bool rateLimitNotified = false;
}

final class _MatchRoom {
  _MatchRoom(Duration? turnLimit)
    : clock = turnLimit == null ? null : TurnClock(turnLimit);

  /// Starts when the first player connects, so a match that nobody could reach
  /// is not lost.
  final TurnClock? clock;
  Timer? _clockTimer;

  final Set<_ConnectedPeer> peers = {};
  final Map<PlayerSeat, Timer> _graceTimers = {};
  final Map<PlayerSeat, DateTime> _graceEnds = {};
  final Map<PlayerSeat, DateTime> _lastEmoteBySeat = {};

  /// How the sides of the players look. A player who comes back says it again.
  final Map<PlayerSeat, MatchLook> looks = {};

  /// The own pictures in [looks]. They are gone once nobody is here.
  final Map<
    (PlayerSeat, MatchPictureKind),
    ({String id, Uint8List file, String owner})
  >
  pictures = {};

  /// Who wants to play again, now that the match is over.
  final Set<PlayerSeat> rematchAskedBy = {};

  /// What the coach says, or will say, about the choice after action `sequence`.
  (int sequence, Future<CoachAdvice?>)? advice;

  bool startsRematch = false;
  String? nextMatchId;
  String? rematchProblem;

  bool isSeatConnected(PlayerSeat seat) =>
      peers.any((peer) => peer.viewer.seat == seat);

  bool get isEmpty => peers.isEmpty && _graceTimers.isEmpty;

  bool allowEmote(PlayerSeat seat, DateTime now, Duration cooldown) {
    final last = _lastEmoteBySeat[seat];
    if (last != null &&
        !now.isBefore(last) &&
        now.difference(last) < cooldown) {
      return false;
    }
    _lastEmoteBySeat[seat] = now;
    return true;
  }

  void startGraceTimer(
    PlayerSeat seat,
    Duration delay,
    DateTime now,
    void Function() onExpired,
  ) {
    _graceTimers[seat]?.cancel();
    _graceEnds[seat] = now.add(delay);
    _graceTimers[seat] = Timer(delay, onExpired);
  }

  /// How long [seat] may still take to come back, or `null` if nobody waits.
  Duration? graceLeft(PlayerSeat seat, DateTime now) {
    final end = _graceTimers.containsKey(seat) ? _graceEnds[seat] : null;
    if (end == null) {
      return null;
    }
    return now.isBefore(end) ? end.difference(now) : Duration.zero;
  }

  void cancelGraceTimer(PlayerSeat seat) {
    _graceTimers.remove(seat)?.cancel();
  }

  void startClockTimer(Duration delay, void Function() onExpired) {
    _clockTimer?.cancel();
    _clockTimer = Timer(delay, onExpired);
  }

  void cancelAllTimers() {
    _clockTimer?.cancel();
    for (final timer in _graceTimers.values) {
      timer.cancel();
    }
    _graceTimers.clear();
  }
}

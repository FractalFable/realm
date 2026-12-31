import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:web_socket/web_socket.dart' show TextDataReceived;

import 'inbound_limits.dart';

/// Shows matches that run on the device of a player, such as those of a voyage,
/// to others.
///
/// The device says what is on its table, and nobody checks whether that is true:
/// it counts nowhere. Nothing of it is kept, so a restart of the server only
/// interrupts it until the devices are back. Until then, those who watch are
/// told to try again.
class SharedMatchHub({
  /// The names of accounts.
  required final Future<Map<String, String>> Function(Iterable<String> ids)
  _findHandles,

  /// The list of matches has changed.
  final void Function()? _onChanged,

  /// How long a match waits for a device that is gone without a word, and after
  /// a start of the server for one that it does not know yet.
  final Duration grace = const Duration(seconds: 60),

  /// As in `MatchSocketHub`.
  final Duration sessionCheck = const Duration(seconds: 30),
  final Duration heartbeat = WatchersMessage.heartbeat,

  /// The setup and the table are far larger than a move.
  final int maxShareBytes = 512 * 1024,
  final int maxWatchBytes = 1024,
  final int maxMessagesPerWindow = 60,
  final Duration rateLimitWindow = const Duration(seconds: 5),
  final int maxPerAccount = 4,
  final int maxWatchers = 50,

  /// How often one account can watch the same match at once.
  final int maxWatchesPerAccount = 4,
  final DateTime Function() clock = DateTime.now,
}) {
  final Map<String, _SharedMatch> _matches = {};
  final DateTime _openedAt = clock();

  /// Registers the two WebSockets and [getSharedMatch] on [app].
  void register(RelicApp app, AuthService auth) {
    final anyone = SessionAuthenticator.anyone(auth);
    app
      ..serveSocket('/api/v1/shared-matches/:matchId/share', anyone, (
        request,
        session,
      ) async {
        final id = request.rawPathParameters[#matchId] ?? '';
        final accountId = session.details.accountId;
        if (!isSharedMatchId(id)) {
          return jsonError(400, 'badRequest', 'This is no ID for a match.');
        }
        final handles = await _findHandles([accountId]);
        // From here on without a pause, so that two do not take the last place.
        final match = _matches[id];
        if (match != null && match.accountId != accountId) {
          return jsonError(403, 'forbidden', 'Somebody else shares this.');
        }
        if (match == null &&
            _matches.values.where((m) => m.accountId == accountId).length >=
                maxPerAccount) {
          return jsonError(409, 'conflict', 'Too many matches at once.');
        }
        final shared = _shareOf(id, accountId, handles[accountId]);
        // It goes away again if the connection does not come.
        _waitForDevice(shared);
        return WebSocketUpgrade(
          (socket) => _onShare(shared, socket, () => auth.isStillOpen(session)),
        );
      })
      ..serveSocket('/api/v1/shared-matches/:matchId/ws', anyone, (
        request,
        session,
      ) {
        final id = request.rawPathParameters[#matchId] ?? '';
        final accountId = session.details.accountId;
        final match = _matches[id];
        if (match == null
            ? clock().difference(_openedAt) < grace
            : match.setup == null) {
          // The table tries again. By then the device can be back.
          return jsonError(
            503,
            'serviceUnavailable',
            'The match is not there yet.',
          );
        }
        if (match != null && !_hasPlace(match, accountId)) {
          return jsonError(409, 'conflict', 'Too many watch this match.');
        }
        return WebSocketUpgrade(
          (socket) =>
              _onWatch(id, accountId, socket, () => auth.isStillOpen(session)),
        );
      })
      ..handleAs(getSharedMatch, anyone, (_, _, body) {
        final setup = _matches[body.matchId]?.setup;
        return setup == null
            ? Err(ApiError(code: .notFound, message: 'This match is over.'))
            : Ok(setup);
      });
  }

  bool _hasPlace(_SharedMatch match, String accountId) =>
      match.watchers.length < maxWatchers &&
      match.watchers.values.where((id) => id == accountId).length <
          maxWatchesPerAccount;

  /// Also when a device comes back, because players can change their names.
  _SharedMatch _shareOf(String id, String accountId, String? handle) =>
      (_matches[id] ??= _SharedMatch(
        id: id,
        accountId: accountId,
        startedAt: clock().toUtc(),
      ))..handle = handle ?? 'Player 1';

  /// The matches that [accountId] can watch, the newest first.
  List<LiveMatchSummaryDto> listFor(String accountId) => [
    for (final match in _matches.values)
      if (match.setup case final setup? when match.accountId != accountId)
        LiveMatchSummaryDto(
          matchId: match.id,
          mode: setup.mode.name,
          p1Handle: match.handle,
          p2Handle: setup.opponentHandle,
          actionCount: match.actionCount,
          startedAt: match.startedAt,
        ),
  ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  void _onShare(
    _SharedMatch match,
    RelicWebSocket socket,
    Future<bool> Function() isSignedIn,
  ) {
    if (_matches[match.id] != match) {
      unawaited(socket.tryClose(1001, 'Try again.'));
      return;
    }
    match.waiting?.cancel();
    final before = match.device;
    match.device = socket;
    if (before != null) {
      unawaited(before.tryClose(1000, 'Shared from another connection.'));
    }
    void sayWatchers() => _send(socket, WatchersMessage(match.watcherCount));
    final timers = [
      Timer.periodic(heartbeat, (_) => sayWatchers()),
      _checkSession(socket, isSignedIn),
    ];
    sayWatchers();
    unawaited(
      _read(
        socket,
        maxBytes: maxShareBytes,
        onText: (json) => _onShared(match, socket, ShareMessage.fromJson(json)),
        onDone: () {
          for (final timer in timers) {
            timer.cancel();
          }
          if (match.device == socket) {
            match.device = null;
            _waitForDevice(match);
          }
        },
      ),
    );
  }

  void _onShared(
    _SharedMatch match,
    RelicWebSocket socket,
    ShareMessage message,
  ) {
    if (match.device != socket || _matches[match.id] != match) return;
    switch (message) {
      case ShareSetupMessage(:final setup):
        // A device that comes back says it again.
        final isNew = match.setup?.matchId != setup.matchId;
        match.setup = setup;
        if (isNew) {
          match
            ..startedAt = clock().toUtc()
            ..actionCount = 0
            ..table = null;
          _onChanged?.call();
        }
      case ShareProgressMessage(:final actionCount):
        if (actionCount != match.actionCount) match.table = null;
        match.actionCount = actionCount;
      case ShareTableMessage(:final state):
        // Whatever the device says, nobody else can play here.
        final setup = match.setup;
        if (setup == null ||
            state.matchId != setup.matchId ||
            state.viewer != ViewerRole.spectator) {
          return;
        }
        match.actionCount = state.sequence;
        // Also while nobody watches: a device sends it before it falls asleep.
        final table = match.table = jsonEncode(
          MatchSnapshotMessage(
            state: state,
            p1Handle: match.handle,
            p2Handle: setup.opponentHandle,
          ).toJson(),
        );
        for (final watcher in match.watchers.keys.toList()) {
          _sendText(watcher, table);
        }
      case ShareEndMessage():
        _end(match);
    }
  }

  void _onWatch(
    String id,
    String accountId,
    RelicWebSocket socket,
    Future<bool> Function() isSignedIn,
  ) {
    final match = _matches[id];
    if (match == null || match.setup == null) {
      // An answer, because a connection that is refused would be tried again.
      _send(socket, const MatchClosedMessage());
      unawaited(socket.tryClose(1000, 'The match is over.'));
      return;
    }
    // Others can have come since the request.
    if (!_hasPlace(match, accountId)) {
      unawaited(socket.tryClose(1013, 'Too many watch this match.'));
      return;
    }
    match.watchers[socket] = accountId;
    // The device sends the table when it hears that somebody is there.
    if (match.table case final table?) _sendText(socket, table);
    _sayWatchers(match);
    final check = _checkSession(socket, isSignedIn);
    unawaited(
      _read(
        socket,
        maxBytes: maxWatchBytes,
        onText: (json) {
          switch (MatchClientMessage.fromJson(json)) {
            case PingMatchMessage():
              _send(socket, const MatchPongMessage());
            case RequestResyncMessage():
              if (match.table case final table?) _sendText(socket, table);
            case _:
              // Those who watch have no say.
              break;
          }
        },
        onDone: () {
          check.cancel();
          if (match.watchers.remove(socket) != null) {
            _sayWatchers(match);
          }
        },
      ),
    );
  }

  void _sayWatchers(_SharedMatch match) {
    if (match.device case final device?) {
      _send(device, WatchersMessage(match.watcherCount));
    }
  }

  void _waitForDevice(_SharedMatch match) {
    if (match.device != null || _matches[match.id] != match) return;
    match
      ..waiting?.cancel()
      ..waiting = Timer(grace, () => _end(match));
  }

  void _end(_SharedMatch match) {
    match.waiting?.cancel();
    if (_matches[match.id] != match) return;
    _matches.remove(match.id);
    final watchers = match.watchers.keys.toList();
    match.watchers.clear();
    for (final watcher in watchers) {
      _send(watcher, const MatchClosedMessage());
      unawaited(watcher.tryClose(1000, 'The match is over.'));
    }
    unawaited(match.device?.tryClose(1000, 'The match is over.'));
    match.device = null;
    if (match.setup != null) _onChanged?.call();
  }

  Timer _checkSession(
    RelicWebSocket socket,
    Future<bool> Function() isSignedIn,
  ) {
    socket.pingInterval = LiveEvent.heartbeatInterval;
    return Timer.periodic(sessionCheck, (_) async {
      try {
        if (!await isSignedIn()) {
          await socket.tryClose(4401, 'Signed out.');
        }
      } on Object catch (e) {
        // The database may be away for a moment. The next check decides.
        stderr.writeln('shared_match_session: ${e.runtimeType}');
      }
    });
  }

  /// Gives each message to [onText], and drops what is too long, too much, or
  /// not understood.
  Future<void> _read(
    RelicWebSocket socket, {
    required int maxBytes,
    required void Function(Map<String, Object?> json) onText,
    required void Function() onDone,
  }) async {
    final window = MessageWindow();
    try {
      await for (final event in socket.events) {
        if (!window.allows(
              clock().toUtc(),
              maxMessagesPerWindow,
              rateLimitWindow,
            ) ||
            event is! TextDataReceived ||
            exceedsUtf8Bytes(event.text, maxBytes)) {
          continue;
        }
        try {
          if (jsonDecode(event.text) case final Map<String, Object?> json) {
            onText(json);
          }
        } on Object catch (e) {
          // Decoders report it as an exception, an ArgumentError, or a TypeError.
          stderr.writeln('shared_match_message: ${e.runtimeType}');
        }
      }
    } on Object catch (e) {
      stderr.writeln('shared_match_read: ${e.runtimeType}');
    } finally {
      onDone();
    }
  }

  static void _send(RelicWebSocket socket, Object message) => _sendText(
    socket,
    jsonEncode(switch (message) {
      WatchersMessage() => message.toJson(),
      MatchServerMessage() => message.toJson(),
      _ => throw ArgumentError.value(message, 'message'),
    }),
  );

  static void _sendText(RelicWebSocket socket, String text) {
    try {
      socket.trySendText(text);
    } on Exception {
      // It is closed, which ends its events, too.
    }
  }

  /// Closes every connection.
  Future<void> close() async {
    final matches = _matches.values.toList();
    _matches.clear();
    for (final match in matches) {
      match.waiting?.cancel();
      for (final socket in [?match.device, ...match.watchers.keys]) {
        await socket.tryClose(1001, 'Server shutting down.');
      }
    }
  }
}

final class _SharedMatch {
  _SharedMatch({
    required this.id,
    required this.accountId,
    required this.startedAt,
  });

  final String id;
  final String accountId;
  DateTime startedAt;
  String handle = '';

  /// `null` until the device has said what it plays. Nobody sees it before.
  SharedMatchSetup? setup;
  int actionCount = 0;

  /// The table as text, as long as it is that of [actionCount]. It is there for
  /// the next one who watches, because the device can be asleep by then.
  String? table;
  RelicWebSocket? device;

  /// The connections of those who watch, with their accounts.
  final Map<RelicWebSocket, String> watchers = {};

  /// How many people that are.
  int get watcherCount => watchers.values.toSet().length;

  /// Ends the match unless its device comes back.
  Timer? waiting;
}

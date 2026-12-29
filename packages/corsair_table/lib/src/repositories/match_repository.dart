import 'dart:async';
import 'dart:convert';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_core/realm_core.dart';
import 'package:web_socket/web_socket.dart';

/// Bidirectional match session transport for online play.
abstract interface class MatchSessionRepository {
  /// Broadcast stream of server messages received on the active match session.
  Stream<MatchServerMessage> get messages;

  /// Broadcast stream emitted when the active connection drops unexpectedly.
  Stream<void> get disconnects;

  /// Connects to the authoritative match session for [matchId].
  Future<void> connect(String matchId);

  /// Sends a [MatchClientMessage] to the authoritative match server.
  Future<void> send(MatchClientMessage message);

  /// Closes the active match session if connected.
  Future<void> disconnect();
}

/// WebSocket-backed [MatchSessionRepository] using `package:web_socket`.
class WebSocketMatchRepository implements MatchSessionRepository {
  /// Creates a [WebSocketMatchRepository] deriving socket URLs from [_config].
  ///
  /// What [_beforeConnect] throws keeps a match from opening.
  WebSocketMatchRepository(
    this._config, {
    this._beforeConnect,
    Future<WebSocket> Function(Uri url)? connectSocket,
    this.silence = const Duration(seconds: 10),
  }) : _connectSocket = connectSocket ?? WebSocket.connect;

  /// After so long without a word, the server is asked for one, and after as long
  /// again, the connection counts as lost. A browser does not notice by itself
  /// when the Wi-Fi is gone. Opening a connection may take this long, too.
  final Duration silence;

  final ClientEndpointConfig _config;
  final Future<void> Function()? _beforeConnect;
  final Future<WebSocket> Function(Uri url) _connectSocket;
  final StreamController<MatchServerMessage> _controller =
      StreamController<MatchServerMessage>.broadcast();
  final StreamController<void> _disconnectController =
      StreamController<void>.broadcast();

  WebSocket? _socket;
  StreamSubscription<WebSocketEvent>? _events;
  Timer? _silenceTimer;
  int _sessionId = 0;
  bool _disconnectNotified = true;
  bool _disposed = false;

  @override
  Stream<MatchServerMessage> get messages => _controller.stream;

  @override
  Stream<void> get disconnects => _disconnectController.stream;

  /// Resolves the WebSocket [Uri] for [matchId] from the endpoint config.
  Uri socketUriFor(String matchId) {
    final httpUri = _config.endpoint(matchWebSocketPath(matchId));
    return httpUri.replace(scheme: httpUri.isScheme('https') ? 'wss' : 'ws');
  }

  @override
  Future<void> connect(String matchId) async {
    if (_disposed) {
      throw StateError('WebSocketMatchRepository has already been disposed.');
    }
    await disconnect();
    final sessionId = ++_sessionId;
    await _beforeConnect?.call();
    if (_disposed || sessionId != _sessionId) {
      return;
    }
    final opening = _connectSocket(socketUriFor(matchId));
    final WebSocket socket;
    try {
      socket = await opening.timeout(silence);
    } on TimeoutException {
      // Nobody waits for it any more.
      unawaited(opening.then(_safeClose, onError: (Object _) {}));
      rethrow;
    }
    if (_disposed || sessionId != _sessionId) {
      await _safeClose(socket);
      return;
    }
    _socket = socket;
    _disconnectNotified = false;
    _events = socket.events.listen(
      (event) => _onEvent(sessionId, event),
      onError: (Object error, StackTrace stackTrace) {
        if (sessionId == _sessionId && !_controller.isClosed) {
          _controller.addError(error, stackTrace);
        }
      },
      onDone: () => _notifyDisconnect(sessionId),
    );
    _listenForSilence(sessionId, socket);
  }

  @override
  Future<void> send(MatchClientMessage message) async {
    final socket = _socket;
    if (socket == null) {
      throw StateError('Cannot send message while match socket is closed.');
    }
    socket.sendText(jsonEncode(message.toJson()));
  }

  @override
  Future<void> disconnect() async {
    _sessionId++;
    _disconnectNotified = true;
    _silenceTimer?.cancel();
    await _events?.cancel();
    _events = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      await _safeClose(socket);
    }
  }

  /// Disconnects and permanently closes the message and disconnect streams.
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    if (!_controller.isClosed) {
      await _controller.close();
    }
    if (!_disconnectController.isClosed) {
      await _disconnectController.close();
    }
  }

  /// Starts to wait for the next word of the server.
  void _listenForSilence(int sessionId, WebSocket socket) {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(silence, () {
      _silenceTimer = Timer(silence, () {
        _notifyDisconnect(sessionId);
        unawaited(_safeClose(socket));
      });
      try {
        socket.sendText(jsonEncode(const PingMatchMessage().toJson()));
        // The browser and the server's own library throw different things.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        // It is closed, which arrives as an event of its own.
      }
    });
  }

  void _onEvent(int sessionId, WebSocketEvent event) {
    if (sessionId != _sessionId) {
      return;
    }
    if (_socket case final socket?) {
      _listenForSilence(sessionId, socket);
    }
    switch (event) {
      case TextDataReceived(:final text):
        final message = _decodeMessage(text);
        if (message != null && !_controller.isClosed) {
          _controller.add(message);
        }
      case CloseReceived():
        _notifyDisconnect(sessionId);
      case BinaryDataReceived():
        break;
    }
  }

  void _notifyDisconnect(int sessionId) {
    if (sessionId != _sessionId) {
      return;
    }
    _socket = null;
    _silenceTimer?.cancel();
    if (_disposed || _disconnectNotified) {
      return;
    }
    _disconnectNotified = true;
    if (!_disconnectController.isClosed) {
      _disconnectController.add(null);
    }
  }

  static MatchServerMessage? _decodeMessage(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, Object?>) {
        return MatchServerMessage.fromJson(decoded);
      }
      if (decoded is Map) {
        return MatchServerMessage.fromJson({
          for (final entry in decoded.entries)
            entry.key.toString(): entry.value,
        });
      }
      return null;
    } on FormatException {
      return null;
      // Protocol decoders raise ArgumentError on unrecognized payloads.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    }
  }

  static Future<void> _safeClose(WebSocket socket) async {
    try {
      await socket.close();
      // WebSocket close can throw platform-specific connection errors.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      // Ignore close failures on already-dropped sockets.
    }
  }
}

/// In-memory [MatchSessionRepository] fake for deterministic unit and widget
/// tests.
class FakeMatchSessionRepository implements MatchSessionRepository {
  /// Creates a [FakeMatchSessionRepository].
  FakeMatchSessionRepository();

  final StreamController<MatchServerMessage> _controller =
      StreamController<MatchServerMessage>.broadcast();
  final StreamController<void> _disconnectController =
      StreamController<void>.broadcast();

  /// History of match IDs passed to [connect].
  final List<String> connectedMatchIds = [];

  /// History of client messages passed to [send].
  final List<MatchClientMessage> sentMessages = [];

  /// Optional error thrown when [connect] is invoked.
  Exception? connectError;

  /// Optional error thrown when [send] is invoked.
  Exception? sendError;

  bool _connected = false;

  /// Whether a session is currently connected.
  bool get isConnected => _connected;

  @override
  Stream<MatchServerMessage> get messages => _controller.stream;

  @override
  Stream<void> get disconnects => _disconnectController.stream;

  @override
  Future<void> connect(String matchId) async {
    if (connectError case final error?) {
      throw error;
    }
    connectedMatchIds.add(matchId);
    _connected = true;
  }

  @override
  Future<void> send(MatchClientMessage message) async {
    if (sendError case final error?) {
      throw error;
    }
    if (!_connected) {
      throw StateError('FakeMatchSessionRepository is not connected.');
    }
    sentMessages.add(message);
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
  }

  /// Pushes a server [message] to active listeners.
  void emit(MatchServerMessage message) {
    if (!_controller.isClosed) {
      _controller.add(message);
    }
  }

  /// Pushes an [error] onto the message stream.
  void emitError(Object error) {
    if (!_controller.isClosed) {
      _controller.addError(error);
    }
  }

  /// Simulates an unexpected WebSocket drop.
  void emitDisconnect() {
    _connected = false;
    if (!_disconnectController.isClosed) {
      _disconnectController.add(null);
    }
  }

  /// Closes the underlying stream controllers.
  Future<void> dispose() async {
    _connected = false;
    if (!_controller.isClosed) {
      await _controller.close();
    }
    if (!_disconnectController.isClosed) {
      await _disconnectController.close();
    }
  }
}

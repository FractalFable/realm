import 'dart:async';
import 'dart:convert';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_core/realm_core.dart';
import 'package:web_socket/web_socket.dart';

/// Bidirectional match session transport for online play.
abstract interface class MatchSessionRepository {
  /// Broadcast stream of server messages received on the active match session.
  Stream<MatchServerMessage> get messages;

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
  WebSocketMatchRepository(
    this._config, {
    Future<WebSocket> Function(Uri url)? connectSocket,
  }) : _connectSocket = connectSocket ?? WebSocket.connect;

  final ClientEndpointConfig _config;
  final Future<WebSocket> Function(Uri url) _connectSocket;
  final StreamController<MatchServerMessage> _controller =
      StreamController<MatchServerMessage>.broadcast();

  WebSocket? _socket;
  StreamSubscription<WebSocketEvent>? _events;
  bool _disposed = false;

  @override
  Stream<MatchServerMessage> get messages => _controller.stream;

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
    final socket = await _connectSocket(socketUriFor(matchId));
    if (_disposed) {
      await _safeClose(socket);
      return;
    }
    _socket = socket;
    _events = socket.events.listen(
      _onEvent,
      onError: (Object error, StackTrace stackTrace) {
        if (!_controller.isClosed) {
          _controller.addError(error, stackTrace);
        }
      },
      onDone: () {
        _socket = null;
      },
    );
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
    await _events?.cancel();
    _events = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      await _safeClose(socket);
    }
  }

  /// Disconnects and permanently closes the message stream.
  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }

  void _onEvent(WebSocketEvent event) {
    switch (event) {
      case TextDataReceived(:final text):
        final message = _decodeMessage(text);
        if (message != null && !_controller.isClosed) {
          _controller.add(message);
        }
      case CloseReceived():
        _socket = null;
      case BinaryDataReceived():
        break;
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

  /// Closes the underlying stream controller.
  Future<void> dispose() async {
    _connected = false;
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}

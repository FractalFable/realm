import 'dart:async';
import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:web_socket/web_socket.dart' show TextDataReceived;

import 'endpoint_handler.dart';
import 'json_response.dart';
import 'socket_route.dart';

/// What a server wants to know of one screen that listens to a [LiveHub].
///
/// Neither function may throw: nobody is there to catch it.
class const LiveScreen({
  /// The screen says something. It can be anything, of any length.
  required final void Function(String text) onText,

  /// The screen is gone.
  required final void Function() onGone,
});

/// Tells every connected screen that something has changed.
///
/// An event is only a hint, and the screen then asks for the current state. So
/// it must not say anything that not everyone here may know, because a socket
/// can stay open for a while after its session has ended.
class LiveHub({
  /// How many screens can listen at once.
  final int maxConnections = 200,

  /// How often every screen hears something, even if nothing changes.
  final Duration heartbeatInterval = LiveEvent.heartbeatInterval,
  final DateTime Function() clock = DateTime.now,
}) {
  final Set<RelicWebSocket> _sockets = {};
  Timer? _heartbeat;
  int _published = 0;

  /// How many screens are listening.
  int get connections => _sockets.length;

  /// Whether there is room for one more screen.
  bool get hasRoom => _sockets.length < maxConnections;

  /// Sends an event of this [type] to every screen. Call it after the change is
  /// stored, or a screen could still fetch the old state.
  void publish(String type) {
    final text = _event(type);
    for (final socket in _sockets.toList()) {
      _send(socket, text);
    }
  }

  void _add(RelicWebSocket socket, LiveScreen Function()? onScreen) {
    if (!hasRoom) {
      // Others took the last places while this one was connecting.
      unawaited(socket.tryClose(1001, 'Too many screens.'));
      return;
    }
    socket.pingInterval = heartbeatInterval; // Finds dead ones.
    _sockets.add(socket);
    final screen = onScreen?.call();
    // Also if nobody wants to know, because an unread stream would pile up.
    socket.events.listen((event) {
      if (event is TextDataReceived) screen?.onText(event.text);
    }, onError: (_) {});
    unawaited(
      socket.done.whenComplete(() {
        _remove(socket);
        screen?.onGone();
      }),
    );
    _send(socket, _event(LiveEvent.heartbeat));
    _heartbeat ??= Timer.periodic(
      heartbeatInterval,
      (_) => publish(LiveEvent.heartbeat),
    );
  }

  void _remove(RelicWebSocket socket) {
    _sockets.remove(socket);
    if (_sockets.isEmpty) {
      _heartbeat?.cancel();
      _heartbeat = null;
    }
  }

  void _send(RelicWebSocket socket, String text) {
    try {
      socket.trySendText(text);
    } on Exception {
      _remove(socket); // One broken connection must not stop the others.
    }
  }

  String _event(String type) {
    final now = clock();
    return jsonEncode(
      LiveEvent(
        type: type,
        eventId: '${now.microsecondsSinceEpoch}-${_published++}',
        occurredAt: now,
      ).toJson(),
    );
  }
}

/// Lets screens listen to a [LiveHub].
extension LiveRoute on RelicApp {
  /// Serves [hub] as a WebSocket at [path] to those that [authenticator] lets
  /// through, as [SocketRoute.serveSocket] does. [onScreen] is called for each
  /// that connects.
  void serveLive<P>(
    String path,
    LiveHub hub,
    Authenticator<P> authenticator, {
    LiveScreen Function(P sender)? onScreen,
  }) => serveSocket(
    path,
    authenticator,
    (_, sender) => hub.hasRoom
        ? WebSocketUpgrade(
            (socket) => hub._add(
              socket,
              onScreen == null ? null : () => onScreen(sender),
            ),
          )
        : jsonError(503, 'serviceUnavailable', 'Too many screens.'),
  );
}

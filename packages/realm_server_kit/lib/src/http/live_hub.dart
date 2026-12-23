import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;

import 'endpoint_handler.dart';
import 'json_response.dart';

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

  void _add(RelicWebSocket socket) {
    if (!hasRoom) {
      // Others took the last places while this one was connecting.
      unawaited(socket.tryClose(1001, 'Too many screens.'));
      return;
    }
    socket.pingInterval = heartbeatInterval; // Finds dead ones.
    _sockets.add(socket);
    // Nobody has anything to say here, but an unread stream would pile up.
    socket.events.listen((_) {}, onError: (_) {});
    unawaited(socket.done.whenComplete(() => _remove(socket)));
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
  /// through (401 or 403), if they come from the server's own pages (403).
  void serveLive<P>(String path, LiveHub hub, Authenticator<P> authenticator) =>
      get(path, (request) async {
        // A browser lets any site open a socket here, with the session cookie.
        if (!isSameOrigin(request)) {
          return jsonError(403, 'forbidden', 'Only the app itself can listen.');
        }
        try {
          if (await authenticator.authenticate(request) case Err(
            :final error,
          )) {
            return jsonError(
              error.code == .forbidden ? 403 : 401,
              error.code.name,
              error.message,
            );
          }
        } on Object catch (e, stack) {
          // The message could hold user data or secrets, so log only the type.
          stderr.writeln('$path: ${e.runtimeType}\n$stack');
          return jsonError(500, 'internalError', 'Something went wrong.');
        }
        if (!hub.hasRoom) {
          return jsonError(503, 'serviceUnavailable', 'Too many screens.');
        }
        return WebSocketUpgrade(hub._add);
      });
}

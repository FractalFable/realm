import 'dart:async';
import 'dart:io' show stderr;

import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:relic/relic.dart' as relic show Result;

import 'endpoint_handler.dart';
import 'json_response.dart';

/// Decides who may open a WebSocket.
extension SocketRoute on RelicApp {
  /// Serves a WebSocket at [path] to those that [authenticator] lets through
  /// (401 or 403), if they come from the server's own pages (403).
  ///
  /// [connect] then answers with a `WebSocketUpgrade`, or with an error.
  void serveSocket<P>(
    String path,
    Authenticator<P> authenticator,
    FutureOr<relic.Result> Function(Request request, P sender) connect,
  ) => get(path, (request) async {
    // A browser lets any site open a socket here, with the session cookie.
    if (!isSameOrigin(request)) {
      return jsonError(403, 'forbidden', 'Only the app itself can connect.');
    }
    try {
      switch (await authenticator.authenticate(request)) {
        case Err(:final error):
          return jsonError(
            error.code == .forbidden ? 403 : 401,
            error.code.name,
            error.message,
          );
        case Ok(value: final sender):
          return await connect(request, sender);
      }
    } on Object catch (e, stack) {
      // The message could hold user data or secrets, so log only the type.
      stderr.writeln('$path: ${e.runtimeType}\n$stack');
      return jsonError(500, 'internalError', 'Something went wrong.');
    }
  });
}

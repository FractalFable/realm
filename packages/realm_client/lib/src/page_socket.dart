import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;
import 'package:web_socket/web_socket.dart';

/// A browser's WebSocket that is given up if it does not open in time.
///
/// A browser opens one WebSocket to a server after the other. One that waits for
/// an answer that never comes, such as after the Wi-Fi was gone, therefore keeps
/// all later ones from opening for minutes. The one of `package:web_socket`
/// cannot be closed before it is open.
class PageSocket._(final web.WebSocket _socket) implements WebSocket {
  final StreamController<WebSocketEvent> _events = StreamController();

  /// Opens a WebSocket at [url], which may take as long as [patience].
  static Future<WebSocket> connect(
    Uri url, {
    Duration patience = const Duration(seconds: 10),
  }) async {
    final socket = web.WebSocket('$url')..binaryType = 'arraybuffer';
    final page = PageSocket._(socket);
    final isOpen = Completer<bool>();
    socket
      ..onopen = ((web.Event _) => isOpen.complete(true)).toJS
      ..onmessage = ((web.MessageEvent event) => page._receive(event.data)).toJS
      // It also comes after an error, which says nothing about its reason.
      ..onclose = ((web.CloseEvent event) {
        if (!isOpen.isCompleted) {
          isOpen.complete(false);
        }
        page._end(CloseReceived(event.code, event.reason));
      }).toJS;
    if (await isOpen.future.timeout(patience, onTimeout: () => false)) {
      return page;
    }
    socket.close();
    throw WebSocketException('The server did not open the connection.');
  }

  void _receive(JSAny? data) {
    if (_events.isClosed) {
      return;
    }
    if (data.isA<JSString>()) {
      _events.add(TextDataReceived((data! as JSString).toDart));
    } else if (data.isA<JSArrayBuffer>()) {
      _events.add(
        BinaryDataReceived((data! as JSArrayBuffer).toDart.asUint8List()),
      );
    }
  }

  void _end(CloseReceived event) {
    if (!_events.isClosed) {
      _events.add(event);
      unawaited(_events.close());
    }
  }

  void _checkIsOpen() {
    if (_events.isClosed) {
      throw WebSocketConnectionClosed();
    }
  }

  @override
  Stream<WebSocketEvent> get events => _events.stream;

  @override
  String get protocol => _socket.protocol;

  @override
  void sendText(String s) {
    _checkIsOpen();
    _socket.send(s.toJS);
  }

  @override
  void sendBytes(Uint8List b) {
    _checkIsOpen();
    _socket.send(b.toJS);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    _checkIsOpen();
    unawaited(_events.close());
    switch ((code, reason)) {
      case (null, _):
        _socket.close();
      case (final code?, null):
        _socket.close(code);
      case (final code?, final reason?):
        _socket.close(code, reason);
    }
  }
}

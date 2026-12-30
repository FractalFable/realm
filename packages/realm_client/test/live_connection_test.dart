import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:test/test.dart';
import 'package:web_socket/web_socket.dart';

class _FakeSocket implements WebSocket {
  final StreamController<WebSocketEvent> server = StreamController();
  final List<String> said = [];
  bool isClosed = false;

  void say(LiveEvent event) =>
      server.add(TextDataReceived(jsonEncode(event.toJson())));

  @override
  Stream<WebSocketEvent> get events => server.stream;

  @override
  Future<void> close([int? code, String? reason]) async {
    if (isClosed) {
      throw WebSocketConnectionClosed();
    }
    isClosed = true;
  }

  @override
  String get protocol => '';

  @override
  void sendBytes(Uint8List b) => throw UnimplementedError();

  @override
  void sendText(String s) =>
      isClosed ? throw WebSocketConnectionClosed() : said.add(s);
}

LiveEvent _event(String type) =>
    LiveEvent(type: type, eventId: '1', occurredAt: .utc(2030));
final _heartbeat = _event(LiveEvent.heartbeat);

void main() {
  late List<Uri> urls;
  late List<_FakeSocket> sockets;
  late List<LiveSignal> heard;
  late bool isDown;
  late LiveConnection connection;
  late StreamSubscription<LiveSignal> listening;

  void run(void Function(FakeAsync time) test) => fakeAsync((time) {
    urls = [];
    sockets = [];
    heard = [];
    isDown = false;
    connection = LiveConnection(
      config: ClientEndpointConfig(
        apiBaseUrl: Uri.parse('https://example.com'),
      ),
      path: '/api/v1/ws',
      connect: (url) async {
        urls.add(url);
        if (isDown) {
          throw WebSocketException('Down.');
        }
        return (sockets..add(_FakeSocket())).last;
      },
    );
    listening = connection.signals.listen(heard.add);
    time.flushMicrotasks();
    test(time);
    unawaited(listening.cancel());
    time.flushMicrotasks();
    expect(time.pendingTimers, isEmpty);
    expect(sockets.every((socket) => socket.isClosed), isTrue);
  });

  test('says when it works, and passes on events but no heartbeats', () {
    run((time) {
      expect('${urls.single}', 'wss://example.com/api/v1/ws');
      expect(heard, isEmpty); // Open, but nothing came through yet.
      sockets.single
        ..say(_heartbeat)
        ..say(_event('orders'))
        ..server.add(TextDataReceived('{"type":"from the future"}'))
        ..server.add(TextDataReceived('?'))
        ..say(_heartbeat);
      time.flushMicrotasks();
      expect(heard, [const LiveConnected(), LiveReceived(_event('orders'))]);
    });
  });

  test('connects again after the server went away', () {
    run((time) {
      sockets.single.say(_heartbeat);
      time.flushMicrotasks();
      isDown = true;
      sockets.single.server.add(CloseReceived(1001));
      time.elapse(const Duration(seconds: 1));
      expect(heard, [
        const LiveConnected(),
        const LiveLost(),
        const LiveLost(),
      ]);
      // It waits longer and longer, but never longer than half a minute.
      time.elapse(const Duration(minutes: 10));
      expect(urls.length, inInclusiveRange(20, 50));
      isDown = false;
      time.elapse(const Duration(seconds: 30));
      expect(sockets, hasLength(2));
      heard.clear();
      sockets.last.say(_heartbeat);
      time.flushMicrotasks();
      expect(heard, [const LiveConnected()]);
    });
  });

  test('says the last thing again on each new connection', () {
    run((time) {
      expect(sockets.single.said, isEmpty);
      connection
        ..say('a')
        ..say('b');
      expect(sockets.single.said, ['a', 'b']);
      isDown = true;
      sockets.single.server.add(CloseReceived(1001));
      time.flushMicrotasks();
      connection.say('c'); // Nobody hears it yet.
      isDown = false;
      time.elapse(const Duration(seconds: 5));
      expect(sockets, hasLength(2));
      expect(sockets.last.said, ['c']);

      // It is closed, but nobody has said so yet.
      sockets.last.isClosed = true;
      connection.say('d');
      expect(sockets.last.said, ['c']);
    });
  });

  test('opens again for the next one who listens', () {
    run((time) {
      connection.say('here');
      sockets.single.say(_heartbeat);
      time.flushMicrotasks();
      unawaited(listening.cancel());
      time.elapse(const Duration(minutes: 5));
      expect(sockets, hasLength(1));
      expect(sockets.single.isClosed, isTrue);

      heard.clear();
      listening = connection.signals.listen(heard.add);
      time.flushMicrotasks();
      expect(sockets, hasLength(2));
      expect(sockets.last.said, ['here']);
      sockets.last.say(_heartbeat);
      time.flushMicrotasks();
      expect(heard, [const LiveConnected()]);
    });
  });

  test('gives up a connection that has gone silent', () {
    run((time) {
      for (var i = 0; i < 4; i++) {
        sockets.single.say(_heartbeat);
        time.elapse(LiveEvent.heartbeatInterval);
      }
      expect(heard, [const LiveConnected()]);
      time.elapse(const Duration(seconds: 40));
      expect(heard, [const LiveConnected(), const LiveLost()]);
      expect(sockets.first.isClosed, isTrue);
      expect(sockets, hasLength(2));
    });
  });

  test('closes a socket that opens after nobody listens any more', () {
    fakeAsync((time) {
      final opening = Completer<WebSocket>();
      unawaited(
        LiveConnection(
          config: ClientEndpointConfig(
            apiBaseUrl: Uri.parse('http://localhost:8080'),
          ),
          path: '/ws',
          connect: (_) => opening.future,
        ).signals.listen((_) {}).cancel(),
      );
      final socket = _FakeSocket();
      opening.complete(socket);
      time.flushMicrotasks();
      expect(socket.isClosed, isTrue);
      expect(time.pendingTimers, isEmpty);
    });
  });
}

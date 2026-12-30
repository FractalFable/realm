import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:test/test.dart';

class _ByHeader implements Authenticator<String> {
  @override
  Future<ApiResult<String>> authenticate(Request request) async =>
      switch (request.headers['x-user']?.single) {
        null => Err(ApiError(code: .unauthorized, message: 'Sign in.')),
        'guest' => Err(ApiError(code: .forbidden, message: 'Staff only.')),
        'broken' => throw const FormatException('A secret.'),
        final user => Ok(user),
      };
}

void main() {
  late RelicApp app;
  late RelicServer server;
  Future<void> serve(
    LiveHub hub, {
    LiveScreen Function(String user)? onScreen,
  }) async {
    app = RelicApp()..serveLive('/ws', hub, _ByHeader(), onScreen: onScreen);
    server = await app.serve(address: InternetAddress.loopbackIPv4, port: 0);
    addTearDown(app.close);
  }

  Future<WebSocket> connect([Map<String, String> headers = const {}]) =>
      WebSocket.connect(
        'ws://127.0.0.1:${server.port}/ws',
        headers: {'sec-fetch-site': 'same-origin', 'x-user': 'ana', ...headers},
      );
  Stream<String> types(WebSocket socket) => socket.map(
    (text) =>
        LiveEvent.fromJson(jsonDecode(text as String) as Map<String, Object?>)
            .type,
  );
  Future<void> until(bool Function() isDone) async {
    for (var i = 0; !isDone() && i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(isDone(), isTrue);
  }

  test('greets every screen, then passes on what is published', () async {
    final hub = LiveHub();
    await serve(hub);
    final sockets = [await connect(), await connect()];
    final heard = [for (final socket in sockets) StreamIterator(types(socket))];
    for (final events in heard) {
      expect(await events.moveNext(), isTrue);
      expect(events.current, LiveEvent.heartbeat);
    }
    hub.publish('orders');
    for (final events in heard) {
      expect(await events.moveNext(), isTrue);
      expect(events.current, 'orders');
    }

    sockets.first.add('Nobody listens to this.');
    await sockets.first.close();
    await until(() => hub.connections == 1);
    hub.publish('orders');
    expect(await heard.last.moveNext(), isTrue);
    await sockets.last.close();
    await until(() => hub.connections == 0);
    hub.publish('orders'); // To nobody.
  });

  test('tells who connects, what they say, and when they are gone', () async {
    final hub = LiveHub(maxConnections: 1);
    final heard = <String>[];
    await serve(
      hub,
      onScreen: (user) {
        heard.add('$user is here');
        return LiveScreen(
          onText: (text) => heard.add('$user: $text'),
          onGone: () => heard.add('$user is gone'),
        );
      },
    );
    final socket = await connect();
    socket
      ..add([1, 2])
      ..add('Hello');
    await until(() => heard.length == 2);
    await expectLater(connect(), throwsA(isA<WebSocketException>()));
    await socket.close();
    await until(() => heard.length == 3);
    expect(heard, ['ana is here', 'ana: Hello', 'ana is gone']);
  });

  test('says something now and then, so that nobody waits in vain', () async {
    await serve(LiveHub(heartbeatInterval: const Duration(milliseconds: 20)));
    final socket = await connect();
    expect(await types(socket).take(3).toList(), [
      for (var i = 0; i < 3; i++) LiveEvent.heartbeat,
    ]);
  });

  test('lets in only the own pages, people who may, and so many', () async {
    await serve(LiveHub(maxConnections: 1));
    Future<void> refuses(Map<String, String> headers, int status) =>
        expectLater(
          connect(headers),
          throwsA(
            isA<WebSocketException>().having(
              (e) => e.httpStatusCode,
              'status',
              status,
            ),
          ),
        );
    await refuses({'sec-fetch-site': 'same-site'}, 403);
    await refuses({'sec-fetch-site': 'cross-site'}, 403);
    await refuses({'x-user': 'guest'}, 403);
    await refuses({'x-user': 'broken'}, 500);
    final first = await connect();
    await refuses({}, 503);
    await first.close();
  });

  test('a socket knows who opens it, and hides why it fails', () async {
    app = RelicApp()
      ..serveSocket('/rooms/:room', _ByHeader(), (request, user) {
        final room = request.rawPathParameters[#room];
        if (room == 'broken') {
          throw const FormatException('A secret.');
        }
        return WebSocketUpgrade((socket) => socket.sendText('$user in $room'));
      });
    server = await app.serve(address: InternetAddress.loopbackIPv4, port: 0);
    addTearDown(app.close);
    final address = '127.0.0.1:${server.port}';
    const headers = {'sec-fetch-site': 'same-origin', 'x-user': 'ana'};

    final socket = await WebSocket.connect(
      'ws://$address/rooms/7',
      headers: headers,
    );
    addTearDown(socket.close);
    expect(await socket.first, 'ana in 7');

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<(int, String)> refusal(
      String room,
      Map<String, String> headers,
    ) async {
      final request = await client.get(
        '127.0.0.1',
        server.port,
        '/rooms/$room',
      );
      headers.forEach(request.headers.set);
      final response = await request.close();
      return (response.statusCode, await utf8.decodeStream(response));
    }

    final (status, body) = await refusal('broken', headers);
    expect(status, 500);
    expect(body, isNot(contains('secret')));
    expect((await refusal('7', {'sec-fetch-site': 'same-origin'})).$1, 401);
    expect((await refusal('7', {'x-user': 'ana'})).$1, 403);
  });

  test('keeps to the limit when everyone connects at once', () async {
    await serve(LiveHub(maxConnections: 3));
    final greeted = await Future.wait([
      for (var i = 0; i < 10; i++)
        connect().then(
          (socket) => types(socket).isEmpty.then((isEmpty) => !isEmpty),
          onError: (Object _) => false,
        ),
    ]);
    expect(greeted.where((isIn) => isIn), hasLength(3));
  });
}

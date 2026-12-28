import 'dart:convert';
import 'dart:io' hide WebSocket, WebSocketException;

import 'package:realm_client/realm_client.dart';
import 'package:realm_client/src/device_session.dart';
import 'package:realm_core/realm_core.dart';
import 'package:test/test.dart';
import 'package:web_socket/web_socket.dart';

/// Answers with the cookies in [gives], and remembers what came.
class _Server(final HttpServer _http) {
  List<String> gives = [];
  Uri? redirectsTo;
  final cookies = <String?>[];
  final origins = <String?>[];

  static Future<_Server> start() async {
    final server = _Server(await HttpServer.bind('localhost', 0));
    addTearDown(() => server._http.close(force: true));
    server._http.listen(server._answer);
    return server;
  }

  Uri get url => Uri.parse('http://localhost:${_http.port}');

  Future<void> _answer(HttpRequest request) async {
    cookies.add(request.headers.value('cookie'));
    origins.add(request.headers.value('origin'));
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      if (cookies.last == null) {
        request.response.statusCode = 401;
        await request.response.close();
      } else {
        await (await WebSocketTransformer.upgrade(request)).close();
      }
      return;
    }
    final response = request.response;
    for (final line in gives) {
      response.headers.add('set-cookie', line);
    }
    if (redirectsTo case final target?) {
      response
        ..statusCode = 302
        ..headers.set('location', '$target');
    }
    response.write(jsonEncode({}));
    await response.close();
  }
}

void main() {
  late _Server server;
  late MemoryAppStorage storage;
  late DateTime now;
  setUp(() async {
    server = await _Server.start();
    storage = MemoryAppStorage();
    now = .utc(2030);
  });

  DeviceSession open([_Server? other]) => DeviceSession(
    ClientEndpointConfig(apiBaseUrl: (other ?? server).url),
    storage,
    clock: () => now,
  );

  Future<void> ask(DeviceSession session, [Uri? url]) async {
    final http = session.openHttp();
    await http.get(url ?? server.url.resolve('/api/v1/x'));
    http.close();
  }

  const life = 'Path=/api/; Secure; HttpOnly; SameSite=Strict';

  test('sends the cookies again, also after a restart', () async {
    final session = open();
    await ask(session);
    expect(server.cookies.last, isNull);
    expect(session.headersFor(server.url), isNull);

    server.gives = [
      'one=1; Max-Age=60; $life',
      'two=2; Expires=Wed, 02 Jan 2030 00:00:00 GMT; $life',
      'open=3; $life',
    ];
    await ask(session);
    server.gives = [];
    await ask(session);
    expect(server.cookies.last, 'one=1; two=2; open=3');
    expect(server.origins.last, '${server.url}');
    expect(session.headersFor(server.url), {'cookie': 'one=1; two=2; open=3'});

    await ask(open());
    expect(server.cookies.last, 'one=1; two=2');
  });

  test('forgets a cookie that ends or that the server takes back', () async {
    server.gives = ['one=1; Max-Age=60; $life', 'two=2; Max-Age=90; $life'];
    await ask(open());
    server.gives = [];
    now = now.add(const Duration(seconds: 60));
    await ask(open());
    expect(server.cookies.last, 'two=2');

    final session = open();
    server.gives = ['two=; Max-Age=0; $life'];
    await ask(session);
    await ask(session);
    expect(server.cookies.last, isNull);
    expect(storage.texts['session'], isNot(contains('two')));
  });

  test('gives the cookies to no other server', () async {
    final other = await _Server.start();
    final session = open();
    server.gives = ['one=1; Max-Age=60; $life'];
    await ask(session);

    other.gives = ['one=stolen; Max-Age=60; $life'];
    await ask(session, other.url);
    expect(other.cookies, [null]);
    expect(other.origins, [null]);
    server.redirectsTo = other.url;
    await ask(session);
    expect(other.cookies, hasLength(1));
    expect(session.headersFor(server.url), {'cookie': 'one=1'});
    expect(session.headersFor(other.url), isNull);
    expect(session.headersFor(Uri.parse('data:,x')), isNull);

    // The app is built for another server later.
    await ask(open(other), other.url);
    expect(other.cookies.last, isNull);
  });

  test('opens WebSockets as the person who is signed in', () async {
    final session = open();
    final url = server.url.replace(scheme: 'ws', path: '/api/v1/ws');
    await expectLater(session.connect(url), throwsA(isA<WebSocketException>()));

    server.gives = ['one=1; Max-Age=60; $life'];
    await ask(session);
    final socket = await session.connect(url);
    expect(await socket.events.first, isA<CloseReceived>());
    expect(server.cookies.last, 'one=1');
    expect(server.origins.last, '${server.url}');
  });

  test('works with a full or damaged storage', () async {
    storage.write('session', '{"server": 1');
    final session = open();
    server.gives = ['one=1; Max-Age=60; $life'];
    await ask(session);
    expect(storage.read('session'), contains('one'));

    storage.isFull = true;
    server.gives = ['one=2; Max-Age=60; $life'];
    await ask(session);
    expect(session.headersFor(server.url), {'cookie': 'one=2'});
    expect(storage.read('session'), isNull, reason: 'the old one has ended');
  });
}

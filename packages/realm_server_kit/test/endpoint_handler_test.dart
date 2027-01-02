import 'dart:convert';
import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:test/test.dart';

typedef _Json = Map<String, Object?>;

_Json _identity(_Json json) => json;

_Json _requireName(_Json json) => json['name'] is String
    ? json
    : throw ArgumentError.value(json['name'], 'name', 'Expected String.');

const _echo = Endpoint<_Json, _Json>.post(
  '/echo',
  decodeRequest: _requireName,
  encodeRequest: _identity,
  decodeResponse: _identity,
  encodeResponse: _identity,
  requiresAuth: false,
);

const _private = Endpoint<_Json, _Json>.get(
  '/private',
  decodeRequest: _identity,
  encodeRequest: _identity,
  decodeResponse: _identity,
  encodeResponse: _identity,
);

const _change = Endpoint<_Json, _Json>.post(
  '/change',
  decodeRequest: _requireName,
  encodeRequest: _identity,
  decodeResponse: _identity,
  encodeResponse: _identity,
);

const _enter = Endpoint<_Json, _Json>.post(
  '/enter',
  decodeRequest: _requireName,
  encodeRequest: _identity,
  decodeResponse: _identity,
  encodeResponse: _identity,
  requiresAuth: false,
);

/// Lets in whoever says who they are.
class _ByHeader implements Authenticator<String> {
  @override
  Future<ApiResult<String>> authenticate(Request request) async =>
      switch (request.headers['x-user']?.single) {
        final user? => Ok(user),
        null => Err(ApiError(code: .unauthorized, message: 'Sign in.')),
      };
}

void main() {
  late RelicApp app;
  late HttpClient client;
  late int port;

  Future<void> start({RateLimiter? limiter}) async {
    app = RelicApp()
      ..handle(_echo, (_, body) {
        if (body['name'] == 'taken') {
          return Err(ApiError(code: .conflict, message: 'Taken.'));
        }
        if (body['name'] == 'crash') {
          throw StateError('secret-value');
        }
        return Ok({'hello': body['name']});
      }, limiter: limiter);
    port = (await app.serve(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    )).port;
    client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await app.close();
    });
  }

  Future<(int, _Json)> post(String body, {String? forwardedFor}) async {
    final request = await client.post('127.0.0.1', port, '/echo');
    request.headers.contentType = ContentType.json;
    if (forwardedFor != null) {
      request.headers.set('x-forwarded-for', forwardedFor);
    }
    request.write(body);
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    return (response.statusCode, jsonDecode(text) as _Json);
  }

  test('decodes the request and encodes the result', () async {
    await start();
    final (status, body) = await post('{"name":"Ana"}');
    expect(status, 200);
    expect(body, {'hello': 'Ana'});
  });

  test('can keep the text of an answer while it is the same', () async {
    var encoded = 0;
    final big = Endpoint<_Json, _Json>.get(
      '/big',
      decodeRequest: _identity,
      encodeRequest: _identity,
      decodeResponse: _identity,
      encodeResponse: (value) {
        encoded++;
        return value;
      },
      requiresAuth: false,
    );
    await start();
    var answer = <String, Object?>{'name': 'Zoë'};
    app.handle(big, (_, _) => Ok(answer), keepsAnswer: true);
    Future<(String?, String)> get() async {
      final response = await (await client.get(
        '127.0.0.1',
        port,
        '/big',
      )).close();
      return (
        '${response.headers.contentType}',
        await utf8.decodeStream(response),
      );
    }

    const type = 'application/json; charset=utf-8';
    expect(await get(), (type, '{"name":"Zoë"}'));
    expect(await get(), (type, '{"name":"Zoë"}'));
    expect(encoded, 1);
    answer = {'name': 'Ana'};
    expect(await get(), (type, '{"name":"Ana"}'));
    expect(encoded, 2);
  });

  test('maps an ApiError to its status', () async {
    await start();
    final (status, body) = await post('{"name":"taken"}');
    expect(status, 409);
    expect(ApiError.fromJson(body).code, ApiErrorCode.conflict);
  });

  test('answers 400 for bad input and names the field', () async {
    await start();
    for (final raw in ['', '{', '[]', '"x"']) {
      expect((await post(raw)).$1, 400, reason: raw);
    }
    final (status, body) = await post('{"name":5}');
    expect(status, 400);
    expect(ApiError.fromJson(body).fieldErrors.keys, ['name']);
  });

  test('answers 413 when the body is too large', () async {
    await start();
    final (status, _) = await post('{"name":"${'x' * 70000}"}');
    expect(status, 413);
  });

  test('hides the cause of an unexpected failure', () async {
    await start();
    final (status, body) = await post('{"name":"crash"}');
    expect(status, 500);
    expect(jsonEncode(body), isNot(contains('secret-value')));
  });

  test('answers 429 above the limit', () async {
    await start(limiter: RateLimiter(maxRequests: 1));
    expect((await post('{"name":"a"}')).$1, 200);
    expect((await post('{"name":"a"}')).$1, 429);
  });

  test('behind a proxy, limits by the address the proxy added', () async {
    await start(limiter: RateLimiter(maxRequests: 1, trustProxy: true));
    Future<int> from(String header) async =>
        (await post('{"name":"a"}', forwardedFor: header)).$1;
    expect(await from('192.0.2.1'), 200);
    expect(await from('192.0.2.2'), 200);
    expect(await from('198.51.100.7, 192.0.2.1'), 429);
  });

  test('without a proxy, ignores X-Forwarded-For', () async {
    await start(limiter: RateLimiter(maxRequests: 1));
    const body = '{"name":"a"}';
    expect((await post(body, forwardedFor: '192.0.2.1')).$1, 200);
    expect((await post(body, forwardedFor: '192.0.2.2')).$1, 429);
  });

  test('refuses to register an endpoint the wrong way round', () {
    expect(
      () => RelicApp().handle(_private, (_, body) => Ok(body)),
      throwsUnsupportedError,
    );
    expect(
      () => RelicApp().handleSignIn(
        _private,
        (_, body) => Ok(Reply(body)),
        limiter: RateLimiter(maxRequests: 1),
      ),
      throwsUnsupportedError,
    );
    expect(
      () => RelicApp().handleAs(_echo, _ByHeader(), (_, _, body) => Ok(body)),
      throwsUnsupportedError,
    );
  });

  group('with sign-in', () {
    setUp(() async {
      app = RelicApp()
        ..handleAs(_private, _ByHeader(), (_, user, _) => Ok({'user': user}))
        ..handleAs(
          _change,
          _ByHeader(),
          (_, user, body) => Ok({'user': user, ...body}),
        )
        ..handleSignIn(_enter, (_, body) {
          if (body['name'] == 'crash') {
            throw StateError('broken');
          }
          final headers = Headers.build(
            (headers) => headers['set-cookie'] = ['a=1', 'b=2'],
          );
          return Ok(Reply(body, headers: headers));
        }, limiter: RateLimiter(maxRequests: 40));
      final server = await app.serve(
        address: InternetAddress.loopbackIPv4,
        port: 0,
      );
      port = server.port;
      client = HttpClient();
      addTearDown(() async {
        client.close(force: true);
        await app.close();
      });
    });

    Future<(HttpClientResponse, _Json)> send(
      String method,
      String path, {
      Map<String, String> headers = const {},
      String body = '{"name":"x"}',
    }) async {
      final request = await client.open(method, '127.0.0.1', port, path);
      headers.forEach(request.headers.set);
      if (method != 'GET') {
        request.write(body);
      }
      final response = await request.close();
      final text = await utf8.decodeStream(response);
      return (response, jsonDecode(text) as _Json);
    }

    const same = {'sec-fetch-site': 'same-origin'};

    test('a handler learns who sent the request', () async {
      final (read, who) = await send(
        'GET',
        '/private',
        headers: {'x-user': 'a'},
      );
      expect(read.statusCode, 200);
      expect(who, {'user': 'a'});
      expect(read.headers.value('cache-control'), 'no-store');
      final (_, changed) = await send(
        'POST',
        '/change',
        headers: {'x-user': 'a', ...same},
      );
      expect(changed, {'user': 'a', 'name': 'x'});
    });

    test('others get 401, before their input is looked at', () async {
      expect((await send('GET', '/private')).$1.statusCode, 401);
      final (response, _) = await send(
        'POST',
        '/change',
        headers: same,
        body: 'not json',
      );
      expect(response.statusCode, 401);
    });

    test('changes have to come from the same origin', () async {
      final host = '127.0.0.1:$port';
      for (final (headers, status) in [
        (same, 200),
        ({'origin': 'http://$host'}, 200),
        ({'origin': 'https://$host'}, 200),
        ({'origin': 'https://example.com', 'host': 'example.com'}, 200),
        ({'origin': 'https://example.com', 'host': 'example.com:443'}, 200),
        (<String, String>{}, 403),
        ({'origin': 'null'}, 403),
        ({'origin': 'http:'}, 403),
        ({'origin': 'https://'}, 403),
        ({'origin': 'http://$host', 'host': ''}, 403),
        ({'origin': 'http://127.0.0.1'}, 403),
        ({'origin': 'http://127.0.0.1:1'}, 403),
        ({'origin': 'ftp://$host'}, 403),
        ({'origin': 'https://evil.example.com', 'host': 'example.com'}, 403),
        ({'sec-fetch-site': 'same-site', 'origin': 'http://$host'}, 403),
        ({'sec-fetch-site': 'cross-site', 'origin': 'http://$host'}, 403),
        ({'sec-fetch-site': 'none'}, 403),
      ]) {
        for (final path in ['/change', '/enter']) {
          final (response, _) = await send(
            'POST',
            path,
            headers: {'x-user': 'a', ...headers},
          );
          expect(response.statusCode, status, reason: '$path $headers');
        }
      }
    });

    test('signing in sets cookies and takes only small bodies', () async {
      final (response, _) = await send('POST', '/enter', headers: same);
      expect(response.headers['set-cookie'], ['a=1', 'b=2']);
      expect(response.headers.value('cache-control'), 'no-store');
      final (large, _) = await send(
        'POST',
        '/enter',
        headers: same,
        body: '{"name":"${'x' * 5000}"}',
      );
      expect(large.statusCode, 413);
    });

    test('no answer may stay in a shared browser', () async {
      final seen = <int>{};
      for (final body in [
        '{"name":"x"}',
        '{',
        '{"name":"crash"}',
        'x' * 5000,
      ]) {
        final (response, _) = await send(
          'POST',
          '/enter',
          headers: same,
          body: body,
        );
        seen.add(response.statusCode);
        expect(response.headers.value('cache-control'), 'no-store');
      }
      for (var i = 0; i < 40; i++) {
        final (response, _) = await send('POST', '/enter');
        seen.add(response.statusCode);
        expect(response.headers.value('cache-control'), 'no-store');
      }
      expect(seen, {200, 400, 413, 500, 403, 429});
    });
  });
}

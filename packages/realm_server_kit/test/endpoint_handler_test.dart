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

  test('refuses to register an endpoint that needs sign-in', () {
    expect(
      () => RelicApp().handle(_private, (_, body) => Ok(body)),
      throwsUnsupportedError,
    );
  });
}

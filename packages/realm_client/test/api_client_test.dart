import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:test/test.dart';

typedef _Json = Map<String, Object?>;

_Json _identity(_Json json) => json;

String _name(_Json json) => switch (json['name']) {
  final String name when name != 'unparsable' => name,
  'unparsable' => throw const FormatException('From a parser.'),
  final other => throw ArgumentError.value(other, 'name'),
};

const _rename = Endpoint<_Json, String>.put(
  '/api/v1/items/:id',
  decodeRequest: _identity,
  encodeRequest: _identity,
  decodeResponse: _name,
  encodeResponse: _encodeName,
);

const _list = Endpoint<_Json, _Json>.get(
  '/api/v1/items',
  decodeRequest: _identity,
  encodeRequest: _identity,
  decodeResponse: _identity,
  encodeResponse: _identity,
);

_Json _encodeName(String name) => {'name': name};

ApiClient _client(
  Future<http.Response> Function(http.Request) answer, {
  Duration timeout = const Duration(seconds: 15),
}) => ApiClient(
  config: ClientEndpointConfig(
    apiBaseUrl: Uri.parse('https://example.com/base'),
  ),
  httpClient: MockClient(answer),
  timeout: timeout,
);

Future<ApiResult<String>> _callRename(ApiClient client) =>
    client.call(_rename, {'name': 'Čaj'}, params: {'id': 'a/b'});

void main() {
  test('sends the typed request and decodes the answer as UTF-8', () async {
    late http.Request sent;
    final client = _client((request) async {
      sent = request;
      return http.Response.bytes(utf8.encode('{"name":"Čaj"}'), 200);
    });
    expect(await _callRename(client), const Ok<String, ApiError>('Čaj'));
    expect(sent.method, 'PUT');
    expect('${sent.url}', 'https://example.com/base/api/v1/items/a%2Fb');
    expect(jsonDecode(utf8.decode(sent.bodyBytes)), {'name': 'Čaj'});
  });

  test('sends no body with GET', () async {
    late http.Request sent;
    final client = _client((request) async {
      sent = request;
      return http.Response('{}', 200);
    });
    expect((await client.call(_list, const {'x': 1})).isOk, isTrue);
    expect(sent.bodyBytes, isEmpty);
  });

  test("returns the server's own error", () async {
    final error = ApiError(code: .conflict, message: 'Taken.');
    final client = _client(
      (_) async => http.Response(jsonEncode(error.toJson()), 409),
    );
    expect((await _callRename(client)).errorOrNull, error);
  });

  test('maps an error page from a proxy by its status', () async {
    for (final (status, code) in [
      (404, ApiErrorCode.notFound),
      (418, ApiErrorCode.badRequest),
      (429, ApiErrorCode.rateLimited),
      (500, ApiErrorCode.internalError),
      (502, ApiErrorCode.serviceUnavailable),
    ]) {
      final client = _client((_) async => http.Response('<html>', status));
      expect((await _callRename(client)).errorOrNull?.code, code);
    }
  });

  test('returns an error for an unreadable answer', () async {
    for (final body in [
      '',
      '<html>',
      '[]',
      '{"name":5}',
      '{"name":"unparsable"}',
    ]) {
      final client = _client((_) async => http.Response(body, 200));
      final result = await _callRename(client);
      expect(
        result.errorOrNull?.code,
        ApiErrorCode.internalError,
        reason: body,
      );
    }
  });

  test('waits longer for a call that needs it', () async {
    final slow = _client(
      (_) => Future.delayed(
        const Duration(milliseconds: 50),
        () => http.Response('{}', 200),
      ),
      timeout: const Duration(milliseconds: 1),
    );
    expect((await slow.call(_list, const <String, Object?>{})).isOk, isFalse);
    final result = await slow.call(
      _list,
      const <String, Object?>{},
      timeout: const Duration(seconds: 10),
    );
    expect(result.isOk, isTrue);
  });

  test('returns networkError when the connection fails or hangs', () async {
    final offline = _client((_) => throw http.ClientException('offline'));
    final badTls = _client((_) => throw const FormatException('tls'));
    final hanging = _client(
      (_) => Completer<http.Response>().future,
      timeout: const Duration(milliseconds: 10),
    );
    for (final client in [offline, badTls, hanging]) {
      final result = await _callRename(client);
      expect(result.errorOrNull?.code, ApiErrorCode.networkError);
    }
  });

  test('gets a file, and tells one that is missing from an error', () async {
    final asked = <String>[];
    final client = _client((request) async {
      asked.add('${request.method} ${request.url}');
      return switch (request.url.pathSegments.last) {
        'cards.bin' => http.Response.bytes([0, 255, 10], 200),
        'none.bin' => http.Response('<html>', 404),
        'moved.bin' => http.Response(
          '',
          307,
          headers: {'location': '/api/cards.bin?v=1'},
        ),
        'round.bin' => http.Response(
          '',
          307,
          headers: {'location': 'round.bin'},
        ),
        'closed.bin' => http.Response('', 401),
        _ => throw http.ClientException('offline'),
      };
    });
    Future<ApiResult<List<int>?>> get(String name) =>
        client.getFile(Uri.parse('https://example.com/files/$name'));
    expect((await get('cards.bin')).valueOrNull, [0, 255, 10]);
    final none = await get('none.bin');
    expect((none.isOk, none.valueOrNull), (true, null));
    expect(
      (await get('closed.bin')).errorOrNull?.code,
      ApiErrorCode.unauthorized,
    );
    expect(
      (await get('lost.bin')).errorOrNull?.code,
      ApiErrorCode.networkError,
    );
    expect(asked.first, 'GET https://example.com/files/cards.bin');
    asked.clear();
    expect((await get('moved.bin')).valueOrNull, [0, 255, 10]);
    expect(asked.last, 'GET https://example.com/api/cards.bin?v=1');
    expect((await get('round.bin')).isOk, isFalse);
  });
}

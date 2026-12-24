import 'dart:convert';
import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// A browser with its own cookies.
class Browser(final int _port) {
  final HttpClient _client = HttpClient();
  final Map<String, String> _cookies = {};

  /// Calls [endpoint] as the app does.
  Future<ApiResult<Res>> call<Req, Res>(
    Endpoint<Req, Res> endpoint,
    Req body,
  ) async {
    final request = await _client.open(
      endpoint.method.wireName,
      '127.0.0.1',
      _port,
      endpoint.path,
    );
    request.headers.set('sec-fetch-site', 'same-origin');
    request.headers.set('cookie', _cookieHeader);
    if (endpoint.method != .get) {
      request.add(utf8.encode(jsonEncode(endpoint.encodeRequest(body))));
    }
    final response = await request.close();
    for (final cookie in response.cookies) {
      _cookies[cookie.name] = cookie.value;
    }
    final json =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, Object?>;
    return response.statusCode == 200
        ? Ok(endpoint.decodeResponse(json))
        : Err(ApiError.fromJson(json));
  }

  /// Gets the file at [path], as an image on a page does.
  Future<({int status, HttpHeaders headers, List<int> body})> download(
    String path,
  ) async {
    final request = await _client.open('GET', '127.0.0.1', _port, path);
    request.headers.set('cookie', _cookieHeader);
    final response = await request.close();
    return (
      status: response.statusCode,
      headers: response.headers,
      body: [for (final chunk in await response.toList()) ...chunk],
    );
  }

  /// Listens for live events, from a page of [site].
  Future<WebSocket> listen({String site = 'same-origin'}) => WebSocket.connect(
    'ws://127.0.0.1:$_port$liveUpdatesPath',
    headers: {'sec-fetch-site': site, 'cookie': _cookieHeader},
  );

  String get _cookieHeader =>
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  /// Drops all connections.
  void close() => _client.close(force: true);
}

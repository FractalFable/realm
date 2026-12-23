import 'dart:convert';
import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';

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
    request.headers.set(
      'cookie',
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
    );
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

  /// Drops all connections.
  void close() => _client.close(force: true);
}

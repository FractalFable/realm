import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Calls typed [Endpoint]s on the server named by [config].
///
/// Never throws for expected failures: a lost connection, a timeout, an error
/// status, and an unreadable answer all come back as an [Err].
class ApiClient({
  required final ClientEndpointConfig config,
  http.Client? httpClient,
  final Duration timeout = const Duration(seconds: 15),
}) {
  /// What the error says about an answer that this version of the app does not
  /// understand, such as one from a newer server.
  static const unreadable = 'The server sent an answer this app cannot read.';

  final http.Client _http = httpClient ?? http.Client();

  /// Sends [body] to [endpoint], filling `:name` path segments from [params].
  /// Some answers need another [timeout], such as when the server has to ask
  /// somebody else first.
  Future<ApiResult<Res>> call<Req, Res>(
    Endpoint<Req, Res> endpoint,
    Req body, {
    Map<String, String> params = const {},
    Duration? timeout,
  }) async {
    final request = http.Request(
      endpoint.method.wireName,
      config.endpoint(endpoint.resolvePath(params)),
    );
    if (endpoint.method != .get && endpoint.method != .delete) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(endpoint.encodeRequest(body));
    }

    final http.Response response;
    try {
      response = await _send(request).timeout(timeout ?? this.timeout);
    } on TimeoutException {
      return Err(
        ApiError(code: .networkError, message: 'The server did not answer.'),
      );
      // Not only ClientException: a TLS failure arrives as its own type.
    } on Exception {
      return Err(
        ApiError(code: .networkError, message: 'Could not reach the server.'),
      );
    }

    final json = _decodeObject(response.bodyBytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return Err(_errorFrom(response.statusCode, json));
    }
    if (json == null) {
      // Not from the server, but from the page of a hotel's network, for example.
      return Err(
        ApiError(
          code: .internalError,
          message: 'Something else than the server answered.',
        ),
      );
    }
    final value = _tryDecode(endpoint.decodeResponse, json);
    return value == null
        ? Err(ApiError(code: .internalError, message: unreadable))
        : Ok(value);
  }

  /// Closes the connection pool. The client cannot be used afterwards.
  void close() => _http.close();

  Future<http.Response> _send(http.Request request) async =>
      await http.Response.fromStream(await _http.send(request));
}

Map<String, Object?>? _decodeObject(List<int> bytes) {
  try {
    return switch (jsonDecode(utf8.decode(bytes))) {
      final Map<String, Object?> json => json,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

T? _tryDecode<T>(
  T Function(Map<String, Object?>) decode,
  Map<String, Object?> json,
) {
  try {
    return decode(json);
    // Realm's fromJson factories report bad wire data as ArgumentError.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    return null;
  } on FormatException {
    return null; // From parsers such as DateTime.parse.
  }
}

/// Prefers the server's own [ApiError]. A proxy may answer with something else.
ApiError _errorFrom(int status, Map<String, Object?>? json) =>
    (json == null ? null : _tryDecode(ApiError.fromJson, json)) ??
    ApiError(
      code: switch (status) {
        401 => .unauthorized,
        403 => .forbidden,
        404 => .notFound,
        409 => .conflict,
        422 => .validationFailed,
        429 => .rateLimited,
        502 || 503 || 504 => .serviceUnavailable,
        >= 400 && < 500 => .badRequest,
        _ => .internalError,
      },
      message: 'The server answered with status $status.',
    );

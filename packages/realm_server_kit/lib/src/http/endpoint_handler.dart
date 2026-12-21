import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;

import 'json_response.dart';
import 'rate_limiter.dart';

/// Registers typed [Endpoint]s, so handlers never touch JSON or status codes.
extension EndpointHandler on RelicApp {
  /// Serves [endpoint] with [run].
  ///
  /// Decodes the request (400 if it is invalid, 413 above [maxBodyBytes]),
  /// applies [limiter] (429), and encodes the result or its [ApiError]. An
  /// unexpected exception becomes a 500 that says nothing about the cause.
  void handle<Req, Res>(
    Endpoint<Req, Res> endpoint,
    FutureOr<ApiResult<Res>> Function(Request request, Req body) run, {
    RateLimiter? limiter,
    int maxBodyBytes = 64 * 1024,
  }) {
    if (endpoint.requiresAuth) {
      // Fail at startup rather than serve a protected route to everyone.
      throw UnsupportedError(
        '${endpoint.path} requires sign-in, which needs realm_auth.',
      );
    }
    add(Method.parse(endpoint.method.wireName), endpoint.path, (request) async {
      if (limiter != null && !limiter.allow(request)) {
        return _error(
          ApiError(code: .rateLimited, message: 'Too many requests.'),
        );
      }
      try {
        final Req body;
        try {
          body = endpoint.decodeRequest(
            await _readJson(request, endpoint.method, maxBodyBytes),
          );
        } on MaxBodySizeExceeded {
          return _error(
            ApiError(code: .badRequest, message: 'Request is too large.'),
            statusCode: 413,
          );
        } on FormatException {
          return _error(
            ApiError(code: .badRequest, message: 'Expected a JSON object.'),
          );
          // Realm's fromJson factories report bad wire data this way.
          // ignore: avoid_catching_errors
        } on ArgumentError catch (e) {
          return _error(
            ApiError(
              code: .badRequest,
              message: 'Invalid request.',
              fieldErrors: {
                if (e.name case final name? when name.trim().isNotEmpty)
                  name: 'Invalid value.',
              },
            ),
          );
        }
        return switch (await run(request, body)) {
          Ok(:final value) => jsonOk(endpoint.encodeResponse(value)),
          Err(:final error) => _error(error),
        };
      } on Object catch (e, stack) {
        // The message could hold user data or secrets, so log only the type.
        stderr.writeln('${endpoint.path}: ${e.runtimeType}\n$stack');
        return _error(
          ApiError(code: .internalError, message: 'Something went wrong.'),
        );
      }
    });
  }
}

Future<Map<String, Object?>> _readJson(
  Request request,
  HttpMethod method,
  int maxBytes,
) async {
  if (method == .get || method == .delete) {
    return const {};
  }
  final raw = await request.readAsString(maxLength: maxBytes);
  return switch (jsonDecode(raw)) {
    final Map<String, Object?> json => json,
    _ => throw const FormatException('Not a JSON object'),
  };
}

Response _error(ApiError error, {int? statusCode}) => Response(
  statusCode ?? _statusCodes[error.code]!,
  body: Body.fromString(jsonEncode(error.toJson()), mimeType: MimeType.json),
);

const _statusCodes = <ApiErrorCode, int>{
  .badRequest: 400,
  .unauthorized: 401,
  .forbidden: 403,
  .notFound: 404,
  .conflict: 409,
  .rateLimited: 429,
  .validationFailed: 422,
  .internalError: 500,
  .serviceUnavailable: 503,
  .networkError: 500,
};

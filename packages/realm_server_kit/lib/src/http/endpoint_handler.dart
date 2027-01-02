import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;

import 'json_response.dart';
import 'rate_limiter.dart';

/// Finds out who sent a request. `realm_auth` has the real ones.
///
/// [P] is what a handler gets to know about them.
abstract interface class Authenticator<P> {
  /// Who sent [request], or the error to answer with instead.
  Future<ApiResult<P>> authenticate(Request request);
}

/// A handler's answer that also sets response [headers], such as a cookie.
class const Reply<T>(final T value, {final Headers? headers});

/// Registers typed [Endpoint]s, so handlers never touch JSON or status codes.
extension EndpointHandler on RelicApp {
  /// Serves [endpoint], which anyone may call, with [run].
  ///
  /// Decodes the request (400 if it is invalid, 413 above [maxBodyBytes]),
  /// applies [limiter] (429), and encodes the result or its [ApiError]. An
  /// unexpected exception becomes a 500 that says nothing about the cause.
  ///
  /// With [keepsAnswer], it encodes a result only once as long as [run] gives
  /// the same object. That is for a big answer that hardly changes.
  void handle<Req, Res>(
    Endpoint<Req, Res> endpoint,
    FutureOr<ApiResult<Res>> Function(Request request, Req body) run, {
    RateLimiter? limiter,
    int maxBodyBytes = 64 * 1024,
    bool keepsAnswer = false,
  }) {
    _requirePublic(endpoint);
    _serve<Req, Res>(endpoint, limiter, keepsAnswer: keepsAnswer, (
      request,
    ) async {
      final body = await _decode(endpoint, request, maxBodyBytes);
      return (await run(request, body)).map(Reply.new);
    });
  }

  /// Like [handle], for signing in and out: [run] can set cookies, and only the
  /// server's own pages may call it (403 for others).
  ///
  /// A [limiter] here counts per address, which the whole venue shares. Leave it
  /// out only if [run] has better limits of its own.
  void handleSignIn<Req, Res>(
    Endpoint<Req, Res> endpoint,
    FutureOr<ApiResult<Reply<Res>>> Function(Request request, Req body) run, {
    RateLimiter? limiter,
  }) {
    _requirePublic(endpoint);
    _serve<Req, Res>(endpoint, limiter, isPrivate: true, (request) async {
      if (!isSameOrigin(request)) {
        return Err(_otherSite);
      }
      return await run(request, await _decode(endpoint, request, _smallBody));
    });
  }

  /// Serves [endpoint] to those that [authenticator] lets through.
  ///
  /// Everything else is as in [handle]. A request that can change something
  /// must come from the server's own pages (403), because the browser also adds
  /// the session cookie to requests that a neighbouring site makes.
  void handleAs<P, Req, Res>(
    Endpoint<Req, Res> endpoint,
    Authenticator<P> authenticator,
    FutureOr<ApiResult<Res>> Function(Request request, P sender, Req body)
    run, {
    RateLimiter? limiter,
    int maxBodyBytes = 64 * 1024,
    bool keepsAnswer = false,
  }) {
    if (!endpoint.requiresAuth) {
      throw UnsupportedError('${endpoint.path} is public, so use handle.');
    }
    _serve<Req, Res>(
      endpoint,
      limiter,
      isPrivate: true,
      keepsAnswer: keepsAnswer,
      (request) async {
        if (endpoint.method != .get && !isSameOrigin(request)) {
          return Err(_otherSite);
        }
        switch (await authenticator.authenticate(request)) {
          case Err(:final error):
            return Err(error);
          case Ok(value: final sender):
            final body = await _decode(endpoint, request, maxBodyBytes);
            return (await run(request, sender, body)).map(Reply.new);
        }
      },
    );
  }

  /// Call it with both types written out. Left to Dart, they can come out wider
  /// than those of [endpoint], and encoding then fails when it runs.
  void _serve<Req, Res>(
    Endpoint<Req, Res> endpoint,
    RateLimiter? limiter,
    Future<ApiResult<Reply<Res>>> Function(Request request) run, {
    bool isPrivate = false,
    bool keepsAnswer = false,
  }) {
    (Res, Uint8List)? last;
    Response ok(Res value, Headers? headers) {
      if (!keepsAnswer) {
        return jsonOk(endpoint.encodeResponse(value), headers: headers);
      }
      final Uint8List bytes;
      if (last case (final answer, final kept) when identical(answer, value)) {
        bytes = kept;
      } else {
        bytes = jsonBytes(endpoint.encodeResponse(value));
        last = (value, bytes);
      }
      return jsonBytesOk(bytes, headers: headers);
    }

    Future<Response> answer(Request request) async {
      if (limiter != null && !limiter.allow(request)) {
        return _error(
          ApiError(code: .rateLimited, message: 'Too many requests.'),
        );
      }
      try {
        return switch (await run(request)) {
          Ok(value: Reply(:final value, :final headers)) => ok(value, headers),
          Err(:final error) => _error(error),
        };
      } on MaxBodySizeExceeded {
        return _error(
          ApiError(code: .badRequest, message: 'Request is too large.'),
          statusCode: 413,
        );
      } on _InvalidRequest catch (e) {
        return _error(e.error);
      } on Object catch (e, stack) {
        // The message could hold user data or secrets, so log only the type.
        stderr.writeln('${endpoint.path}: ${e.runtimeType}\n$stack');
        return _error(
          ApiError(code: .internalError, message: 'Something went wrong.'),
        );
      }
    }

    add(Method.parse(endpoint.method.wireName), endpoint.path, (request) async {
      final response = await answer(request);
      return isPrivate ? _notStored(response) : response;
    });
  }
}

/// Whether a browser sent [request] from a page on this server's own origin.
///
/// Browsers say so in `Sec-Fetch-Site`, which a page cannot change. Older ones
/// send only `Origin`, which then has to name the host that was called. The
/// scheme is not compared, because a proxy in front handles HTTPS.
bool isSameOrigin(Request request) {
  final site = request.headers['sec-fetch-site'];
  if (site != null) {
    return site.length == 1 && site.single == 'same-origin';
  }
  final origin = Uri.tryParse(request.headers['origin']?.singleOrNull ?? '');
  final host = request.headers['host']?.singleOrNull;
  if (origin == null || host == null || origin.host.isEmpty) {
    return false;
  }
  final own = Uri.tryParse('${origin.scheme}://$host');
  return const {'http', 'https'}.contains(origin.scheme) &&
      own != null &&
      own.host == origin.host &&
      own.port == origin.port;
}

final _otherSite = ApiError(
  code: .forbidden,
  message: 'This request must come from the app itself.',
);

/// Enough for an address, two passwords and a token.
const _smallBody = 4 * 1024;

/// Fail at startup rather than serve a protected route to everyone.
void _requirePublic(Endpoint<Object?, Object?> endpoint) {
  if (endpoint.requiresAuth) {
    throw UnsupportedError('${endpoint.path} requires sign-in: use handleAs.');
  }
}

/// Keeps what one person saw out of the cache of a shared tablet.
Response _notStored(Response response) => response.copyWith(
  headers: response.headers.transform(
    (headers) => headers['cache-control'] = const ['no-store'],
  ),
);

class const _InvalidRequest(final ApiError error) implements Exception;

Future<Req> _decode<Req>(
  Endpoint<Req, Object?> endpoint,
  Request request,
  int maxBytes,
) async {
  try {
    return endpoint.decodeRequest(
      await _readJson(request, endpoint.method, maxBytes),
    );
  } on FormatException {
    throw _InvalidRequest(
      ApiError(code: .badRequest, message: 'Expected a JSON object.'),
    );
    // Realm's fromJson factories report bad wire data this way.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (e) {
    throw _InvalidRequest(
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

import 'dart:convert';
import 'dart:io' show stderr;

import 'package:meta/meta.dart';
import 'package:relic/relic.dart';

import 'json_response.dart';
import 'rate_limiter.dart';

/// What a device shows for a web app that somebody put on its home screen.
///
/// It comes from the server, because a file in the web build would have the
/// same name and icon for every operator.
@immutable
class const WebAppManifest({
  /// The name under the icon.
  required final String name,

  /// The path of the app, such as `/staff/`. Everything below it belongs to the
  /// app, and it is also what the device knows the app by, so it must not change.
  required final String path,

  /// A square PNG picture, if there is one.
  final ({String path, int side})? icon,
}) {
  /// The manifest as browsers read it.
  Map<String, Object?> toJson() => {
    'id': path,
    'name': name,
    'short_name': name,
    'start_url': path,
    'scope': path,
    'display': 'standalone',
    if (icon case final icon?)
      'icons': [
        {
          'src': icon.path,
          'sizes': '${icon.side}x${icon.side}',
          'type': 'image/png',
        },
      ],
  };
}

/// Serves a [WebAppManifest] to everybody.
extension ServeWebAppManifest on RelicApp {
  /// Answers at [route] with what [load] returns, at most as often per address
  /// as [limiter] allows.
  void serveManifest(
    String route,
    Future<WebAppManifest> Function() load, {
    required RateLimiter limiter,
  }) => get(route, (request) async {
    if (!limiter.allow(request)) {
      return jsonError(429, 'rateLimited', 'Too many requests.');
    }
    try {
      return Response.ok(
        body: Body.fromString(
          jsonEncode((await load()).toJson()),
          mimeType: const MimeType('application', 'manifest+json'),
        ),
        // So that a new name or icon arrives.
        headers: Headers.build(
          (headers) => headers['cache-control'] = const ['no-cache'],
        ),
      );
    } on Object catch (e, stack) {
      stderr.writeln('$route: ${e.runtimeType}\n$stack');
      return jsonError(500, 'internalError', 'Something went wrong.');
    }
  });
}

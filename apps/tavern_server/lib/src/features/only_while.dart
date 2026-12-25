import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart';

/// Parts of the server that can be off for a while.
extension OnlyWhile on RelicApp {
  /// Answers with 404 on [path] and everything below it, unless [isOn] says at
  /// that moment that it is on. The routes themselves are registered as always.
  void onlyWhile(bool Function() isOn, String path) => use(
    path,
    (next) =>
        (request) => isOn()
        ? next(request)
        : jsonError(
            404,
            'notFound',
            'This venue has turned this off.',
            headers: Headers.build(
              // It can be on again at any time.
              (headers) => headers['cache-control'] = const ['no-store'],
            ),
          ),
  );
}

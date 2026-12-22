import 'dart:async';

import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:relic/relic.dart' hide Result;

import 'endpoint_handler.dart';
import 'json_response.dart';
import 'rate_limiter.dart';

/// App-neutral server specification for creating a Realm [RelicApp].
@immutable
class RealmServerSpec({
  required final String serviceName,

  /// Called for every bootstrap request, so it may read a database.
  required final FutureOr<Map<String, Object?>> Function() bootstrapPayload,

  /// Limits bootstrap requests per address.
  final RateLimiter? bootstrapLimiter,
}) {
  this {
    if (serviceName.trim().isEmpty) {
      throw ArgumentError.value(
        serviceName,
        'serviceName',
        'Service name must not be empty.',
      );
    }
  }
}

/// Builds a [RelicApp] pre-wired with standard `/health` and
/// `/api/v1/bootstrap` routes, plus optional app-specific [configureRoutes].
RelicApp createRealmApp(
  RealmServerSpec spec, {
  void Function(RelicApp app)? configureRoutes,
}) {
  final app = RelicApp()
    ..get(
      '/health',
      (_) => jsonOk({'status': 'ok', 'service': spec.serviceName}),
    )
    ..handle(
      _bootstrap,
      (_, _) async => Ok(await spec.bootstrapPayload()),
      limiter: spec.bootstrapLimiter,
    );

  configureRoutes?.call(app);
  return app;
}

/// Each app has its own payload type, so this passes the JSON on as it is.
const _bootstrap = Endpoint<EmptyPayload, Map<String, Object?>>.get(
  '/api/v1/bootstrap',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: _same,
  encodeResponse: _same,
  requiresAuth: false,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _same(Map<String, Object?> json) => json;

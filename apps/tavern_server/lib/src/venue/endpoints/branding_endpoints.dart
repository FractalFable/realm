import 'dart:io' show stderr;

import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/branding_service.dart';

/// Registers the routes with which admins change the venue's branding, and the
/// one where everybody gets its logo. [logoReads] limits how often.
void registerBrandingEndpoints(
  RelicApp app,
  BrandingService branding,
  AuthService auth, {
  required RateLimiter logoReads,
}) {
  final admin = SessionAuthenticator.admin(auth);
  Future<ApiResult<EmptyPayload>> done(Future<ApiResult<void>> change) async =>
      (await change).map((_) => const EmptyPayload());
  app
    ..handleAs(
      saveBranding,
      admin,
      (_, current, body) =>
          done(branding.save(body, by: current.details.accountId)),
    )
    ..handleAs(
      setLogo,
      admin,
      (_, current, body) =>
          done(branding.setLogo(body, by: current.details.accountId)),
      maxBodyBytes: _maxUpload,
    )
    ..handleAs(
      deleteLogo,
      admin,
      (_, current, _) =>
          done(branding.deleteLogo(by: current.details.accountId)),
    )
    ..get(logoRoute, (request) async {
      if (!logoReads.allow(request)) {
        return _noLogo(429, 'rateLimited', 'Too many requests.');
      }
      try {
        final file = await branding.logoFile(request.rawPathParameters[#id]!);
        return file == null
            ? _noLogo(404, 'notFound', 'There is no such logo.')
            : Response.ok(
                body: Body.fromData(file, mimeType: _png),
                headers: Headers.build((headers) {
                  // Another logo has another address.
                  headers['cache-control'] = const [
                    'public, max-age=604800, immutable',
                  ];
                  headers['x-content-type-options'] = const ['nosniff'];
                }),
              );
      } on Object catch (e, stack) {
        stderr.writeln('$logoRoute: ${e.runtimeType}\n$stack');
        return _noLogo(500, 'internalError', 'Something went wrong.');
      }
    });
}

const _png = MimeType('image', 'png');

/// In Base64, which has 4 characters for 3 bytes, and the rest.
const _maxUpload = maxLogoBytes * 4 ~/ 3 + 1024;

Response _noLogo(int status, String code, String message) => jsonError(
  status,
  code,
  message,
  headers: Headers.build(
    (headers) => headers['cache-control'] = const ['no-store'],
  ),
);

import 'dart:io' show stderr;

import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/event_repository.dart' show PhotoOwner;
import '../services/event_service.dart';

/// Registers the routes for events and photos. Guests see what is published,
/// and admins change it.
///
/// [reads] limits how often guests ask, and [photoReads] how many photos they
/// get. A gallery has many of those.
void registerEventEndpoints(
  RelicApp app,
  EventService events,
  AuthService auth, {
  required RateLimiter reads,
  required RateLimiter photoReads,
}) {
  final admin = SessionAuthenticator.admin(auth);
  Future<ApiResult<EmptyPayload>> done(Future<ApiResult<void>> change) async =>
      (await change).map((_) => const EmptyPayload());
  app
    ..handle(
      getEvents,
      (_, _) async => Ok(await events.loadPublished()),
      limiter: reads,
    )
    ..handleAs(
      getAllEvents,
      admin,
      (_, _, _) async => Ok(await events.loadAll()),
    )
    ..handleAs(saveEvent, admin, (_, _, body) => done(events.saveEvent(body)))
    ..handleAs(
      deleteEvent,
      admin,
      (_, _, body) => done(events.delete(.event, body.id)),
    )
    ..handleAs(
      saveGallery,
      admin,
      (_, _, body) => done(events.saveGallery(body)),
    )
    ..handleAs(
      deleteGallery,
      admin,
      (_, _, body) => done(events.delete(.gallery, body.id)),
    )
    ..handleAs(
      deletePhoto,
      admin,
      (_, _, body) => done(events.deletePhoto(body.id)),
    );
  for (final (endpoint, owner) in [
    (setEventPhoto, PhotoOwner.event),
    (addGalleryPhoto, PhotoOwner.gallery),
  ]) {
    app.handleAs(
      endpoint,
      admin,
      (_, _, body) => done(events.addPhoto(owner, body)),
      maxBodyBytes: _maxUpload,
    );
  }
  for (final (path, isSmall) in [
    (photoRoute, false),
    (smallPhotoRoute, true),
  ]) {
    app.get(path, (request) async {
      if (!photoReads.allow(request)) {
        return _noPhoto(429, 'rateLimited', 'Too many requests.');
      }
      try {
        final photo = await events.photoFile(
          request.rawPathParameters[#id]!,
          isSmall: isSmall,
        );
        // Someone who may not see it does not hear that it exists.
        if (photo == null ||
            !photo.isPublished &&
                (await admin.authenticate(request)).valueOrNull == null) {
          return _noPhoto(404, 'notFound', 'There is no such photo.');
        }
        return Response.ok(
          body: Body.fromData(photo.file, mimeType: _jpeg),
          headers: Headers.build((headers) {
            // Its file never changes. But an admin can take it down, so it must
            // not stay on the devices of guests for long, or in a proxy.
            headers['cache-control'] = [
              if (photo.isPublished) 'private, max-age=3600' else 'no-store',
            ];
            headers['x-content-type-options'] = const ['nosniff'];
          }),
        );
      } on Object catch (e, stack) {
        stderr.writeln('$path: ${e.runtimeType}\n$stack');
        return _noPhoto(500, 'internalError', 'Something went wrong.');
      }
    });
  }
}

const _jpeg = MimeType('image', 'jpeg');

/// Both files in Base64, which has 4 characters for 3 bytes, and the rest.
const _maxUpload = (maxPhotoBytes + maxSmallPhotoBytes) * 4 ~/ 3 + 1024;

Response _noPhoto(int status, String code, String message) => jsonError(
  status,
  code,
  message,
  headers: Headers.build(
    (headers) => headers['cache-control'] = const ['no-store'],
  ),
);

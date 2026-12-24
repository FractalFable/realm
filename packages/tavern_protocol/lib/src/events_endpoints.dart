import 'package:realm_protocol/realm_protocol.dart';

import 'events.dart';

/// `GET /api/v1/events`: what guests can see: published events that are not
/// long over, and published galleries that have photos.
///
/// The server does not know the venue's time zone, so an app still has to leave
/// out events that have ended.
const getEvents = Endpoint<EmptyPayload, EventsDto>.get(
  '/api/v1/events',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: EventsDto.fromJson,
  encodeResponse: _encodeEvents,
  requiresAuth: false,
);

/// `GET /api/v1/events/all`: every event and gallery. This and everything below
/// need an admin.
const getAllEvents = Endpoint<EmptyPayload, EventsDto>.get(
  '/api/v1/events/all',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: EventsDto.fromJson,
  encodeResponse: _encodeEvents,
);

/// `POST /api/v1/events/save`: adds or changes an event.
const saveEvent = Endpoint<SaveEventRequest, EmptyPayload>.post(
  '/api/v1/events/save',
  decodeRequest: SaveEventRequest.fromJson,
  encodeRequest: _encodeSaveEvent,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/events/delete`: removes an event and its photo for good.
const deleteEvent = Endpoint<EventsIdRequest, EmptyPayload>.post(
  '/api/v1/events/delete',
  decodeRequest: EventsIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/events/photo`: gives an event a photo, instead of the one it
/// had.
const setEventPhoto = Endpoint<AddPhotoRequest, EmptyPayload>.post(
  '/api/v1/events/photo',
  decodeRequest: AddPhotoRequest.fromJson,
  encodeRequest: _encodeAddPhoto,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/galleries/save`: adds or changes a gallery.
const saveGallery = Endpoint<SaveGalleryRequest, EmptyPayload>.post(
  '/api/v1/galleries/save',
  decodeRequest: SaveGalleryRequest.fromJson,
  encodeRequest: _encodeSaveGallery,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/galleries/delete`: removes a gallery and its photos for good.
const deleteGallery = Endpoint<EventsIdRequest, EmptyPayload>.post(
  '/api/v1/galleries/delete',
  decodeRequest: EventsIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/galleries/photo`: adds a photo at the end of a gallery.
const addGalleryPhoto = Endpoint<AddPhotoRequest, EmptyPayload>.post(
  '/api/v1/galleries/photo',
  decodeRequest: AddPhotoRequest.fromJson,
  encodeRequest: _encodeAddPhoto,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/photos/delete`: removes a photo from its event or gallery for
/// good.
const deletePhoto = Endpoint<EventsIdRequest, EmptyPayload>.post(
  '/api/v1/photos/delete',
  decodeRequest: EventsIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// Where a photo is, as a JPEG file. Anyone can get it if its event or gallery
/// is published, and otherwise only admins.
const photoRoute = '/api/v1/photos/:id';

/// Where the version of a photo with few pixels is, for lists.
const smallPhotoRoute = '/api/v1/photos/:id/small';

/// The path of the photo with this [id].
String photoPath(String id, {bool isSmall = false}) =>
    (isSmall ? smallPhotoRoute : photoRoute).replaceFirst(
      ':id',
      Uri.encodeComponent(id),
    );

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeEvents(EventsDto value) => value.toJson();

Map<String, Object?> _encodeSaveEvent(SaveEventRequest value) => value.toJson();

Map<String, Object?> _encodeSaveGallery(SaveGalleryRequest value) =>
    value.toJson();

Map<String, Object?> _encodeAddPhoto(AddPhotoRequest value) => value.toJson();

Map<String, Object?> _encodeId(EventsIdRequest value) => value.toJson();

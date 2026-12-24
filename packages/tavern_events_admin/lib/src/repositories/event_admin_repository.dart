import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
// The methods below have the same names.
import 'package:tavern_protocol/tavern_protocol.dart' as api;

/// Reads and changes the venue's events and photo galleries. The server lets
/// only admins do it.
abstract interface class EventAdminRepository {
  /// Fetches every event and gallery, also what guests do not see.
  Future<ApiResult<EventsDto>> fetch();

  /// Adds or changes an event.
  Future<ApiResult<void>> saveEvent(SaveEventRequest request);

  /// Removes an event and its photo.
  Future<ApiResult<void>> deleteEvent(String id);

  /// Gives an event a photo, instead of the one it had.
  Future<ApiResult<void>> setEventPhoto(AddPhotoRequest request);

  /// Adds or changes a gallery.
  Future<ApiResult<void>> saveGallery(SaveGalleryRequest request);

  /// Removes a gallery and its photos.
  Future<ApiResult<void>> deleteGallery(String id);

  /// Adds a photo at the end of a gallery.
  Future<ApiResult<void>> addGalleryPhoto(AddPhotoRequest request);

  /// Removes a photo.
  Future<ApiResult<void>> deletePhoto(String id);

  /// Where the version of a photo with few pixels is.
  Uri smallPhotoUrl(String id);
}

/// Talks to the Tavern server.
final class ApiEventAdminRepository implements EventAdminRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiEventAdminRepository(this._api);

  final ApiClient _api;

  /// A phone on a slow network needs a while for a photo.
  static const _uploadTimeout = Duration(minutes: 1);

  @override
  Future<ApiResult<EventsDto>> fetch() =>
      _api.call(getAllEvents, const EmptyPayload());

  @override
  Future<ApiResult<void>> saveEvent(SaveEventRequest request) =>
      _api.call(api.saveEvent, request);

  @override
  Future<ApiResult<void>> deleteEvent(String id) =>
      _api.call(api.deleteEvent, EventsIdRequest(id));

  @override
  Future<ApiResult<void>> setEventPhoto(AddPhotoRequest request) =>
      _api.call(api.setEventPhoto, request, timeout: _uploadTimeout);

  @override
  Future<ApiResult<void>> saveGallery(SaveGalleryRequest request) =>
      _api.call(api.saveGallery, request);

  @override
  Future<ApiResult<void>> deleteGallery(String id) =>
      _api.call(api.deleteGallery, EventsIdRequest(id));

  @override
  Future<ApiResult<void>> addGalleryPhoto(AddPhotoRequest request) =>
      _api.call(api.addGalleryPhoto, request, timeout: _uploadTimeout);

  @override
  Future<ApiResult<void>> deletePhoto(String id) =>
      _api.call(api.deletePhoto, EventsIdRequest(id));

  @override
  Uri smallPhotoUrl(String id) =>
      _api.config.endpoint(photoPath(id, isSmall: true));
}

/// Keeps events in memory. For tests and previews.
///
/// It neither sorts nor checks as the server does: put errors in [errors].
final class FakeEventAdminRepository implements EventAdminRepository {
  /// Creates a fake with [events] and [galleries].
  FakeEventAdminRepository({this.events = const [], this.galleries = const []});

  /// The events as they are now.
  List<EventDto> events;

  /// The galleries as they are now.
  List<GalleryDto> galleries;

  /// The answers to the next calls, whatever they are: an error, or `null` if
  /// the call works.
  final List<ApiError?> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  int _added = 0;

  String get _newId => 'new-${++_added}';

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  static EventDto _withPhoto(EventDto event, PhotoDto? photo) => EventDto(
    id: event.id,
    title: event.title,
    description: event.description,
    time: event.time,
    photo: photo,
    isPublished: event.isPublished,
  );

  static GalleryDto _withPhotos(GalleryDto gallery, List<PhotoDto> photos) =>
      GalleryDto(
        id: gallery.id,
        title: gallery.title,
        photos: photos,
        isPublished: gallery.isPublished,
      );

  @override
  Future<ApiResult<EventsDto>> fetch() =>
      _answer(() => EventsDto(events: events, galleries: galleries));

  @override
  Future<ApiResult<void>> saveEvent(SaveEventRequest request) => _answer(() {
    final old = events.where((event) => event.id == request.id).firstOrNull;
    final saved = EventDto(
      id: request.id ?? _newId,
      title: request.title,
      description: request.description,
      time: request.time,
      photo: old?.photo,
      isPublished: request.isPublished,
    );
    events = [
      for (final event in events)
        if (event.id == request.id) saved else event,
      if (request.id == null) saved,
    ];
  });

  @override
  Future<ApiResult<void>> deleteEvent(String id) => _answer(() {
    events = [
      for (final event in events)
        if (event.id != id) event,
    ];
  });

  @override
  Future<ApiResult<void>> setEventPhoto(AddPhotoRequest request) => _answer(() {
    final photo = PhotoDto(id: _newId, width: 400, height: 300);
    events = [
      for (final event in events)
        if (event.id == request.id) _withPhoto(event, photo) else event,
    ];
  });

  @override
  Future<ApiResult<void>> saveGallery(SaveGalleryRequest request) =>
      _answer(() {
        final old = galleries.where((g) => g.id == request.id).firstOrNull;
        final saved = GalleryDto(
          id: request.id ?? _newId,
          title: request.title,
          photos: old?.photos ?? const [],
          isPublished: request.isPublished,
        );
        galleries = [
          if (request.id == null) saved,
          for (final gallery in galleries)
            if (gallery.id == request.id) saved else gallery,
        ];
      });

  @override
  Future<ApiResult<void>> deleteGallery(String id) => _answer(() {
    galleries = [
      for (final gallery in galleries)
        if (gallery.id != id) gallery,
    ];
  });

  @override
  Future<ApiResult<void>> addGalleryPhoto(AddPhotoRequest request) =>
      _answer(() {
        final photo = PhotoDto(id: _newId, width: 400, height: 300);
        galleries = [
          for (final gallery in galleries)
            if (gallery.id == request.id)
              _withPhotos(gallery, [...gallery.photos, photo])
            else
              gallery,
        ];
      });

  @override
  Future<ApiResult<void>> deletePhoto(String id) => _answer(() {
    events = [
      for (final event in events)
        if (event.photo?.id == id) _withPhoto(event, null) else event,
    ];
    galleries = [
      for (final gallery in galleries)
        _withPhotos(gallery, [
          for (final photo in gallery.photos)
            if (photo.id != id) photo,
        ]),
    ];
  });

  @override
  Uri smallPhotoUrl(String id) =>
      Uri(scheme: 'https', host: 'example.com', path: '$id.jpg');
}

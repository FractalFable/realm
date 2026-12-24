import 'dart:typed_data';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/event_repository.dart';
import 'jpeg.dart';

/// Publishes the venue's events and photo galleries.
class EventService(
  final EventRepository _events, {
  final DateTime Function() clock = DateTime.now,
}) {
  /// What guests can see.
  ///
  /// Events are in the venue's local time, which the server does not know. So
  /// this has a few that are over already, and the app leaves those out.
  Future<EventsDto> loadPublished() {
    final now = clock().toUtc();
    // An event can go on into the next day, and the venue can be almost a day
    // behind UTC.
    return _events.loadPublished(
      since: DateTime.utc(now.year, now.month, now.day - 2),
    );
  }

  /// Every event and gallery, for admins.
  Future<EventsDto> loadAll() => _events.loadAll();

  /// Adds or changes an event.
  Future<ApiResult<void>> saveEvent(SaveEventRequest event) async {
    final description = event.description;
    final error = _check({
      'title': isEventTitle(event.title),
      'description': description == null || isEventDescription(description),
    });
    return error == null ? await _events.saveEvent(event) : Err(error);
  }

  /// Adds or changes a gallery.
  Future<ApiResult<void>> saveGallery(SaveGalleryRequest gallery) async {
    final error = _check({'title': isEventTitle(gallery.title)});
    return error == null ? await _events.saveGallery(gallery) : Err(error);
  }

  /// Removes an event or a gallery, with its photos.
  Future<ApiResult<void>> delete(PhotoOwner owner, String id) =>
      _events.delete(owner, id);

  /// Removes a photo.
  Future<ApiResult<void>> deletePhoto(String id) => _events.deletePhoto(id);

  /// The file of a photo, and whether guests can see it. `null` if there is no
  /// such photo.
  Future<({Uint8List file, bool isPublished})?> photoFile(
    String id, {
    required bool isSmall,
  }) => _events.photoFile(id, isSmall: isSmall);

  /// Adds a photo to an event or a gallery, without what the file says besides
  /// the picture.
  Future<ApiResult<void>> addPhoto(
    PhotoOwner owner,
    AddPhotoRequest request,
  ) async {
    final photo = cleanJpeg(request.photo);
    final small = cleanJpeg(request.small);
    final error = _check({
      'photo': _fits(photo, side: maxPhotoSide, bytes: maxPhotoBytes),
      'small': _fits(small, side: maxSmallPhotoSide, bytes: maxSmallPhotoBytes),
    });
    return error == null
        ? await _events.addPhoto(
            owner,
            request.id,
            photo: photo!,
            small: small!.file,
          )
        : Err(error);
  }

  static bool _fits(Jpeg? photo, {required int side, required int bytes}) =>
      photo != null &&
      photo.width <= side &&
      photo.height <= side &&
      photo.file.length <= bytes;

  /// The error for the fields that are not valid, or `null`.
  static ApiError? _check(Map<String, bool> validity) {
    final errors = {
      for (final MapEntry(key: name, value: isValid) in validity.entries)
        if (!isValid) name: 'invalid',
    };
    return errors.isEmpty
        ? null
        : ApiError(
            code: .validationFailed,
            message: 'Check ${errors.keys.join(', ')}.',
            fieldErrors: errors,
          );
  }
}

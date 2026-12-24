import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// A photo on the server. `photoPath` says where the picture itself is.
@immutable
class const PhotoDto({
  required final String id,

  /// In pixels, so that an app can leave room for it.
  required final int width,
  required final int height,
}) {
  /// Decodes a [PhotoDto] from JSON.
  factory PhotoDto.fromJson(Map<String, Object?> json) => PhotoDto(
    id: field(json, 'id'),
    width: _sideField(json, 'width'),
    height: _sideField(json, 'height'),
  );

  /// Serializes this photo to JSON.
  Map<String, Object?> toJson() => {'id': id, 'width': width, 'height': height};

  @override
  bool operator ==(Object other) =>
      other is PhotoDto &&
      other.id == id &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(id, width, height);

  @override
  String toString() => 'PhotoDto($id, $width x $height)';
}

/// Something that happens at the venue, such as a quiz or a concert.
@immutable
class const EventDto({
  required final String id,
  required final LocalizedText title,
  required final LocalizedText? description,
  required final EventTime time,
  required final PhotoDto? photo,

  /// Whether guests can see it.
  required final bool isPublished,
}) {
  /// Decodes an [EventDto] from JSON.
  factory EventDto.fromJson(Map<String, Object?> json) => EventDto(
    id: field(json, 'id'),
    title: LocalizedText.fromJson(field(json, 'title')),
    description: _descriptionField(json),
    time: _timeFromJson(json),
    photo: switch (field<Map<String, Object?>?>(json, 'photo')) {
      null => null,
      final photo => PhotoDto.fromJson(photo),
    },
    isPublished: field(json, 'isPublished'),
  );

  /// Serializes this event to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title.toJson(),
    'description': ?description?.toJson(),
    ..._timeToJson(time),
    'photo': ?photo?.toJson(),
    'isPublished': isPublished,
  };

  @override
  bool operator ==(Object other) =>
      other is EventDto &&
      other.id == id &&
      other.title == title &&
      other.description == description &&
      other.time == time &&
      other.photo == photo &&
      other.isPublished == isPublished;

  @override
  int get hashCode =>
      Object.hash(id, title, description, time, photo, isPublished);

  @override
  String toString() => 'EventDto(${toJson()})';
}

/// Photos that belong together, such as those of one evening.
@immutable
class GalleryDto({
  required final String id,
  required final LocalizedText title,
  required List<PhotoDto> photos,

  /// Whether guests can see it.
  required final bool isPublished,
}) {
  /// Decodes a [GalleryDto] from JSON.
  factory GalleryDto.fromJson(Map<String, Object?> json) => GalleryDto(
    id: field(json, 'id'),
    title: LocalizedText.fromJson(field(json, 'title')),
    photos: listField(json, 'photos', PhotoDto.fromJson),
    isPublished: field(json, 'isPublished'),
  );

  /// In the order in which they were added.
  final List<PhotoDto> photos = List.unmodifiable(photos);

  /// Serializes this gallery to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title.toJson(),
    'photos': [for (final photo in photos) photo.toJson()],
    'isPublished': isPublished,
  };

  @override
  bool operator ==(Object other) =>
      other is GalleryDto &&
      other.id == id &&
      other.title == title &&
      listEquals(other.photos, photos) &&
      other.isPublished == isPublished;

  @override
  int get hashCode =>
      Object.hash(id, title, Object.hashAll(photos), isPublished);

  @override
  String toString() => 'GalleryDto(${toJson()})';
}

/// The venue's events and photo galleries.
@immutable
class EventsDto({
  required List<EventDto> events,
  required List<GalleryDto> galleries,
}) {
  /// Decodes an [EventsDto] from JSON.
  factory EventsDto.fromJson(Map<String, Object?> json) => EventsDto(
    events: listField(json, 'events', EventDto.fromJson),
    galleries: listField(json, 'galleries', GalleryDto.fromJson),
  );

  /// By time, the earliest first.
  final List<EventDto> events = List.unmodifiable(events);

  /// The newest first.
  final List<GalleryDto> galleries = List.unmodifiable(galleries);

  /// Serializes these to JSON.
  Map<String, Object?> toJson() => {
    'events': [for (final event in events) event.toJson()],
    'galleries': [for (final gallery in galleries) gallery.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is EventsDto &&
      listEquals(other.events, events) &&
      listEquals(other.galleries, galleries);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(events), Object.hashAll(galleries));
}

/// Adds an event, or changes everything about one but its photo.
@immutable
class const SaveEventRequest({
  /// The event to change, or `null` for a new one.
  required final String? id,
  required final LocalizedText title,
  required final LocalizedText? description,
  required final EventTime time,
  required final bool isPublished,
}) {
  /// Decodes a [SaveEventRequest] from JSON.
  factory SaveEventRequest.fromJson(Map<String, Object?> json) =>
      SaveEventRequest(
        id: field(json, 'id'),
        title: LocalizedText.fromJson(field(json, 'title')),
        description: _descriptionField(json),
        time: _timeFromJson(json),
        isPublished: field(json, 'isPublished'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'title': title.toJson(),
    'description': ?description?.toJson(),
    ..._timeToJson(time),
    'isPublished': isPublished,
  };
}

/// Adds a gallery, or changes everything about one but its photos.
@immutable
class const SaveGalleryRequest({
  /// The gallery to change, or `null` for a new one.
  required final String? id,
  required final LocalizedText title,
  required final bool isPublished,
}) {
  /// Decodes a [SaveGalleryRequest] from JSON.
  factory SaveGalleryRequest.fromJson(Map<String, Object?> json) =>
      SaveGalleryRequest(
        id: field(json, 'id'),
        title: LocalizedText.fromJson(field(json, 'title')),
        isPublished: field(json, 'isPublished'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'title': title.toJson(),
    'isPublished': isPublished,
  };
}

/// Adds a photo to an event, instead of the one it had, or to a gallery, after
/// the others. Both versions are JPEG files.
@immutable
class const AddPhotoRequest({
  /// The event or the gallery.
  required final String id,
  required final Uint8List photo,

  /// The same photo for lists, with few pixels.
  required final Uint8List small,
}) {
  /// Decodes an [AddPhotoRequest] from JSON.
  factory AddPhotoRequest.fromJson(Map<String, Object?> json) =>
      AddPhotoRequest(
        id: field(json, 'id'),
        photo: _bytesField(json, 'photo'),
        small: _bytesField(json, 'small'),
      );

  /// Serializes this request to JSON, with the files as Base64.
  Map<String, Object?> toJson() => {
    'id': id,
    'photo': base64Encode(photo),
    'small': base64Encode(small),
  };
}

/// Names one event, gallery, or photo.
@immutable
class const EventsIdRequest(final String id) {
  /// Decodes an [EventsIdRequest] from JSON.
  factory EventsIdRequest.fromJson(Map<String, Object?> json) =>
      EventsIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

LocalizedText? _descriptionField(Map<String, Object?> json) =>
    switch (field<Map<String, Object?>?>(json, 'description')) {
      null => null,
      final text => LocalizedText.fromJson(text),
    };

EventTime _timeFromJson(Map<String, Object?> json) => EventTime(
  day: dateField(json, 'day'),
  startsAt: OpeningPeriod.parseTime(field(json, 'starts'), 'starts'),
  endsAt: switch (field<String?>(json, 'ends')) {
    null => null,
    final ends => OpeningPeriod.parseTime(ends, 'ends'),
  },
);

Map<String, Object?> _timeToJson(EventTime time) => {
  'day': dateText(time.day),
  'starts': time.starts,
  'ends': ?time.ends,
};

int _sideField(Map<String, Object?> json, String key) {
  final side = field<int>(json, key);
  return side > 0
      ? side
      : throw ArgumentError.value(side, key, 'Expected 1 or more pixels.');
}

Uint8List _bytesField(Map<String, Object?> json, String key) {
  try {
    return base64Decode(field(json, key));
  } on FormatException {
    // Without the value, which can be very long.
    throw ArgumentError.value('...', key, 'Expected Base64.');
  }
}

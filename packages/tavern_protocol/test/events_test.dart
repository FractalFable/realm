import 'dart:convert';
import 'dart:typed_data';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

const _photo = PhotoDto(id: 'p1', width: 1600, height: 1200);
final _title = LocalizedText(const {'en': 'Quiz', 'sl': 'Kviz'});
final _time = EventTime(day: .utc(2026, 12, 31), startsAt: 1200, endsAt: 60);

EventDto _event({
  String id = 'e1',
  LocalizedText? title,
  LocalizedText? description,
  EventTime? time,
  PhotoDto? photo = _photo,
  bool isPublished = true,
}) => EventDto(
  id: id,
  title: title ?? _title,
  description: description,
  time: time ?? _time,
  photo: photo,
  isPublished: isPublished,
);

GalleryDto _gallery({
  String id = 'g1',
  LocalizedText? title,
  List<PhotoDto> photos = const [_photo],
  bool isPublished = true,
}) => GalleryDto(
  id: id,
  title: title ?? _title,
  photos: photos,
  isPublished: isPublished,
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) =>
    endpoint.decodeRequest(_wire(endpoint.encodeRequest(body)));

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('events and galleries survive the trip', () {
    final all = EventsDto(
      events: [
        _event(description: LocalizedText(const {'en': 'Bring\nfriends.'})),
        _event(
          id: 'e2',
          time: EventTime(day: .utc(2027), startsAt: 0),
          photo: null,
          isPublished: false,
        ),
      ],
      galleries: [
        _gallery(),
        _gallery(id: 'g2', photos: const []),
      ],
    );
    for (final endpoint in [getEvents, getAllEvents]) {
      final received = endpoint.decodeResponse(
        _wire(endpoint.encodeResponse(all)),
      );
      expect(received, all);
      expect(received.hashCode, all.hashCode);
    }
    expect(() => all.events.add(_event()), throwsUnsupportedError);
    expect(() => all.galleries.first.photos.clear(), throwsUnsupportedError);
  });

  test('events and galleries that differ in anything are not equal', () {
    final text = LocalizedText(const {'en': 'Other'});
    for (final other in [
      _event(id: 'e2'),
      _event(title: text),
      _event(description: text),
      _event(time: EventTime(day: .utc(2026, 12, 31), startsAt: 1200)),
      _event(photo: null),
      _event(photo: const PhotoDto(id: 'p1', width: 1600, height: 1)),
      _event(isPublished: false),
    ]) {
      expect(other, isNot(_event()));
    }
    for (final other in [
      _gallery(id: 'g2'),
      _gallery(title: text),
      _gallery(photos: const []),
      _gallery(isPublished: false),
    ]) {
      expect(other, isNot(_gallery()));
    }
  });

  test('damaged data names the field', () {
    for (final (key, value) in [
      ('id', null),
      ('title', 'Quiz'),
      ('description', 'Quiz'),
      ('day', '2026-02-30'),
      ('starts', '24:00'),
      ('ends', '2'),
      ('photo', 'p1'),
      ('isPublished', 'yes'),
    ]) {
      final json = {..._event().toJson(), key: value};
      expect(() => EventDto.fromJson(json), _refuses(key), reason: key);
      if (key != 'id' && key != 'photo') {
        expect(() => SaveEventRequest.fromJson(json), _refuses(key));
      }
    }
    for (final (key, value) in [
      ('photos', null),
      ('photos', [1]),
      ('isPublished', null),
    ]) {
      final json = {..._gallery().toJson(), key: value};
      expect(() => GalleryDto.fromJson(json), _refuses(key));
    }
    for (final key in ['width', 'height']) {
      final json = {..._photo.toJson(), key: 0};
      expect(() => PhotoDto.fromJson(json), _refuses(key));
    }
  });

  test('requests survive the trip', () {
    for (final id in [null, 'e1']) {
      final event = _send(
        saveEvent,
        SaveEventRequest(
          id: id,
          title: _title,
          description: id == null ? null : _title,
          time: _time,
          isPublished: false,
        ),
      );
      expect((event.id, event.title, event.time), (id, _title, _time));
      expect(event.description, id == null ? isNull : _title);
      expect(event.isPublished, isFalse);
      final gallery = _send(
        saveGallery,
        SaveGalleryRequest(id: id, title: _title, isPublished: true),
      );
      expect(
        (gallery.id, gallery.title, gallery.isPublished),
        (id, _title, true),
      );
    }
    for (final endpoint in [deleteEvent, deleteGallery, deletePhoto]) {
      expect(_send(endpoint, const EventsIdRequest('x')).id, 'x');
    }
    for (final endpoint in [setEventPhoto, addGalleryPhoto]) {
      final sent = _send(
        endpoint,
        AddPhotoRequest(
          id: 'x',
          photo: Uint8List.fromList([255, 216, 0]),
          small: Uint8List.fromList([1]),
        ),
      );
      expect(sent.id, 'x');
      expect(sent.photo, [255, 216, 0]);
      expect(sent.small, [1]);
    }
  });

  test('a photo that is not Base64 names the field, and not the data', () {
    expect(
      () => AddPhotoRequest.fromJson(const {
        'id': 'x',
        'photo': 'secret!',
        'small': '',
      }),
      throwsA(
        isA<ArgumentError>()
            .having((e) => e.name, 'name', 'photo')
            .having((e) => '$e', 'text', isNot(contains('secret'))),
      ),
    );
  });

  test('a photo has a path for each size', () {
    expect(photoPath('p1'), '/api/v1/photos/p1');
    expect(photoPath('p1', isSmall: true), '/api/v1/photos/p1/small');
    expect(photoPath('../x'), '/api/v1/photos/..%2Fx');
  });
}

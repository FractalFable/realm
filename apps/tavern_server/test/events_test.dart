import 'dart:typed_data';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';
import 'sample_jpeg.dart';

final _title = LocalizedText(const {'en': 'Quiz', 'sl': 'Kviz'});

SaveEventRequest _event({
  String? id,
  LocalizedText? title,
  LocalizedText? description,
  DateTime? day,
  bool isPublished = true,
}) => SaveEventRequest(
  id: id,
  title: title ?? _title,
  description: description,
  time: EventTime(day: day ?? .utc(9000), startsAt: 1200),
  isPublished: isPublished,
);

SaveGalleryRequest _gallery({LocalizedText? title, bool isPublished = true}) =>
    SaveGalleryRequest(
      id: null,
      title: title ?? _title,
      isPublished: isPublished,
    );

AddPhotoRequest _photo(String id, {Uint8List? photo, Uint8List? small}) =>
    AddPhotoRequest(
      id: id,
      photo: photo ?? sampleJpeg(),
      small: small ?? sampleJpeg(width: 480, height: 320),
    );

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<EventsDto> all() async =>
      (await venue.boss.call(getAllEvents, const EmptyPayload())).valueOrNull!;
  Future<EventsDto> public() async =>
      (await venue.guest.call(getEvents, const EmptyPayload())).valueOrNull!;
  void expectError(
    ApiResult<Object?> result,
    ApiErrorCode code, [
    Map<String, String> fields = const {},
  ]) {
    expect(result.errorOrNull?.code, code);
    expect(result.errorOrNull!.fieldErrors, fields);
  }

  test('guests see the events and photos that an admin published', () async {
    await venue.boss.call(saveEvent, _event());
    await venue.boss.call(saveEvent, _event(isPublished: false));
    await venue.boss.call(saveGallery, _gallery());
    final gallery = (await all()).galleries.single.id;
    expect((await public()).galleries, isEmpty);
    expect(
      (await venue.boss.call(addGalleryPhoto, _photo(gallery))).isOk,
      isTrue,
    );
    final event = (await public()).events.single;
    expect(
      (await venue.boss.call(setEventPhoto, _photo(event.id))).isOk,
      isTrue,
    );
    final seen = await public();
    expect(seen.events.single.title, _title);
    expect(seen.galleries.single.photos, hasLength(1));

    for (final photo in [
      seen.events.single.photo!,
      seen.galleries.single.photos.single,
    ]) {
      expect((photo.width, photo.height), (1200, 800));
      final large = await venue.guest.download(photoPath(photo.id));
      expect(large.status, 200);
      expect(large.body, sampleJpeg());
      expect(large.headers.value('content-type'), 'image/jpeg');
      expect(large.headers.value('x-content-type-options'), 'nosniff');
      expect(
        large.headers.value('cache-control'),
        allOf(contains('private'), contains('max-age=3600')),
      );
      final small = await venue.guest.download(
        photoPath(photo.id, isSmall: true),
      );
      expect(small.body, sampleJpeg(width: 480, height: 320));
    }
  });

  test('only admins get a photo that is not published', () async {
    await venue.boss.call(saveEvent, _event(isPublished: false));
    final event = (await all()).events.single.id;
    await venue.boss.call(setEventPhoto, _photo(event));
    final id = (await all()).events.single.photo!.id;
    for (final isSmall in [true, false]) {
      final path = photoPath(id, isSmall: isSmall);
      final admin = await venue.boss.download(path);
      expect(admin.status, 200);
      expect(admin.headers.value('cache-control'), 'no-store');
      for (final other in [venue.waiter, venue.guest]) {
        final refused = await other.download(path);
        expect(refused.status, 404);
        expect(refused.headers.value('cache-control'), 'no-store');
      }
    }
    await venue.boss.call(saveEvent, _event(id: event));
    expect((await venue.guest.download(photoPath(id))).status, 200);
    await venue.boss.call(deletePhoto, EventsIdRequest(id));
    expect((await venue.guest.download(photoPath(id))).status, 404);
    expect((await venue.guest.download(photoPath("x' OR 1"))).status, 404);
  });

  test('only admins change anything, or see all of it', () async {
    await venue.boss.call(saveEvent, _event());
    await venue.boss.call(saveGallery, _gallery());
    final before = await all();
    final event = before.events.single.id;
    final gallery = before.galleries.single.id;
    for (final request in <Future<ApiResult<Object?>> Function(Browser)>[
      (who) => who.call(getAllEvents, const EmptyPayload()),
      (who) => who.call(saveEvent, _event()),
      (who) => who.call(saveGallery, _gallery()),
      (who) => who.call(setEventPhoto, _photo(event)),
      (who) => who.call(addGalleryPhoto, _photo(gallery)),
      (who) => who.call(deleteEvent, EventsIdRequest(event)),
      (who) => who.call(deleteGallery, EventsIdRequest(gallery)),
      (who) => who.call(deletePhoto, EventsIdRequest(event)),
    ]) {
      expectError(await request(venue.waiter), .forbidden);
      expectError(await request(venue.guest), .unauthorized);
    }
    expect(await all(), before);
    await venue.boss.call(deleteEvent, EventsIdRequest(event));
    await venue.boss.call(deleteGallery, EventsIdRequest(gallery));
    expect(await all(), EventsDto(events: const [], galleries: const []));
  });

  test('guests do not get events that are long over', () async {
    final today = DateTime.now().toUtc();
    for (final daysAgo in [0, 1, 4]) {
      final day = today.subtract(Duration(days: daysAgo));
      await venue.boss.call(saveEvent, _event(day: day));
    }
    expect((await public()).events, hasLength(2));
    expect((await all()).events, hasLength(3));
  });

  test('stores nothing but the picture', () async {
    await venue.boss.call(saveGallery, _gallery());
    final gallery = (await all()).galleries.single.id;
    final place = segment(0xe1, 'Exif 46.05N'.codeUnits);
    await venue.boss.call(
      addGalleryPhoto,
      _photo(
        gallery,
        photo: sampleJpeg(extra: place, after: place),
        small: sampleJpeg(width: 1, height: 1, extra: place),
      ),
    );
    final id = (await all()).galleries.single.photos.single.id;
    expect((await venue.guest.download(photoPath(id))).body, sampleJpeg());
    expect(
      (await venue.guest.download(photoPath(id, isSmall: true))).body,
      sampleJpeg(width: 1, height: 1),
    );
  });

  test('refuses bad input', () async {
    final long = LocalizedText({'en': 'x' * 1001});
    expectError(
      await venue.boss.call(saveEvent, _event(title: long, description: long)),
      .validationFailed,
      {'title': 'invalid', 'description': 'invalid'},
    );
    expectError(
      await venue.boss.call(saveGallery, _gallery(title: long)),
      .validationFailed,
      {'title': 'invalid'},
    );
    await venue.boss.call(saveGallery, _gallery());
    final gallery = (await all()).galleries.single.id;
    final svg = Uint8List.fromList('<svg></svg>'.codeUnits);
    for (final (field, bad) in [
      ('photo', _photo(gallery, photo: svg)),
      ('photo', _photo(gallery, photo: sampleJpeg(width: 1601))),
      ('photo', _photo(gallery, photo: sampleJpeg(height: 1601))),
      ('photo', _photo(gallery, photo: _heavy(17))),
      ('small', _photo(gallery, small: svg)),
      ('small', _photo(gallery, small: sampleJpeg())),
      ('small', _photo(gallery, small: _heavy(2))),
    ]) {
      expectError(
        await venue.boss.call(addGalleryPhoto, bad),
        .validationFailed,
        {field: 'invalid'},
      );
    }
    expect((await all()).galleries.single.photos, isEmpty);
    expect(
      (await venue.boss.call(
        addGalleryPhoto,
        _photo(gallery, photo: _heavy(16), small: _heavy(1)),
      )).isOk,
      isTrue,
    );
  });

  test('a venue without events has none of this', () async {
    final other = await openVenue(postgres, hasEvents: false);
    for (final path in [getEvents.path, getAllEvents.path, photoPath('x')]) {
      expect((await other.boss.download(path)).status, 404);
    }
    final bootstrap = await other.guest.call(
      getVenueBootstrap,
      const EmptyPayload(),
    );
    expect(bootstrap.valueOrNull!.capabilities.eventsEnabled, isFalse);
  });
}

/// A small picture with [parts] tables of 65,000 bytes in its file.
Uint8List _heavy(int parts) => sampleJpeg(
  width: 1,
  height: 1,
  extra: [
    for (var i = 0; i < parts; i++) ...segment(0xdb, List.filled(65000 - 4, 1)),
  ],
);

import 'dart:io';
import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'old_menu.dart';
import 'sample_jpeg.dart';

final _title = LocalizedText(const {'en': 'Quiz "1"', 'sl': 'Kviz'});
final _small = sampleJpeg(width: 480, height: 320);

SaveEventRequest _event({
  String? id,
  LocalizedText? description,
  DateTime? day,
  int startsAt = 1200,
  int? endsAt,
  bool isPublished = true,
}) => SaveEventRequest(
  id: id,
  title: _title,
  description: description,
  time: EventTime(
    day: day ?? .utc(2026, 12, 31),
    startsAt: startsAt,
    endsAt: endsAt,
  ),
  isPublished: isPublished,
);

SaveGalleryRequest _gallery({String? id, bool isPublished = true}) =>
    SaveGalleryRequest(id: id, title: _title, isPublished: isPublished);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  Future<TavernDatabase> open(String url, {Directory? migrations}) async =>
      (await TavernDatabase.open(
        {'DATABASE_URL': url},
        defaultMigrations: migrations ?? Directory('migrations'),
        defaultAuthMigrations: Directory(
          '../../packages/realm_auth/migrations',
        ),
      ))!;

  late String url;
  late EventRepository events;
  late Pool<void> pool;
  setUp(() async {
    url = postgres.url(await postgres.createDatabase());
    final database = await open(url);
    events = database.events;
    pool = openDatabase(url);
    addTearDown(() async {
      await pool.close();
      await database.close();
    });
  });

  Future<ApiResult<void>> addPhoto(
    PhotoOwner owner,
    String id, {
    int width = 1200,
  }) => events.addPhoto(
    owner,
    id,
    photo: cleanJpeg(sampleJpeg(width: width))!,
    small: _small,
  );
  Future<int> photoCount() async =>
      (await pool.execute('SELECT count(*) FROM photos')).single.single! as int;
  Future<void> fill(int photos, String gallery) => pool.execute('''
INSERT INTO photos (gallery_id, width, height, file, small_file)
SELECT '$gallery', 1, 1, 'x', 'x' FROM generate_series(1, $photos)''');

  test('events come back as they were saved, the earliest first', () async {
    final text = LocalizedText(const {'en': 'Bring\nfriends.'});
    await events.saveEvent(_event(day: .utc(2027), endsAt: 0));
    await events.saveEvent(_event(description: text, isPublished: false));
    await events.saveEvent(_event(startsAt: 0));
    final all = (await events.loadAll()).events;
    expect(all.map((e) => (e.time, e.description, e.isPublished)), [
      (EventTime(day: .utc(2026, 12, 31), startsAt: 0), null, true),
      (EventTime(day: .utc(2026, 12, 31), startsAt: 1200), text, false),
      (EventTime(day: .utc(2027), startsAt: 1200, endsAt: 0), null, true),
    ]);
    expect(all.first.title, _title);

    final id = all.first.id;
    await events.saveEvent(_event(id: id, day: .utc(2028)));
    expect((await events.loadAll()).events.last.id, id);
    expect((await events.delete(.event, id)).isOk, isTrue);
    expect((await events.loadAll()).events, hasLength(2));
  });

  test('guests get what is published, and not over for days', () async {
    await events.saveEvent(_event(isPublished: false));
    await events.saveEvent(_event(day: .utc(2026, 12, 29)));
    await events.saveEvent(_event(day: .utc(2026, 12, 30)));
    for (final isPublished in [true, false, true]) {
      await events.saveGallery(_gallery(isPublished: isPublished));
    }
    final [_, hidden, oldest] = (await events.loadAll()).galleries;
    await addPhoto(.gallery, hidden.id);
    await addPhoto(.gallery, oldest.id);
    final public = await events.loadPublished(since: .utc(2026, 12, 30));
    expect(public.events.single.time.day, DateTime.utc(2026, 12, 30));
    expect(public.galleries.single.id, oldest.id); // The newest has no photos.
  });

  test('an event has one photo, and a gallery many in order', () async {
    await events.saveEvent(_event());
    await events.saveGallery(_gallery());
    var all = await events.loadAll();
    final (event, gallery) = (all.events.single.id, all.galleries.single.id);
    for (final width in [900, 700, 800]) {
      expect((await addPhoto(.event, event, width: width)).isOk, isTrue);
      expect((await addPhoto(.gallery, gallery, width: width)).isOk, isTrue);
    }
    all = await events.loadAll();
    expect(all.events.single.photo!.width, 800);
    final photos = all.galleries.single.photos;
    expect(photos.map((p) => (p.width, p.height)), [
      (900, 800),
      (700, 800),
      (800, 800),
    ]);
    expect(await photoCount(), 4);

    // Saving changes no photos.
    await events.saveEvent(_event(id: event));
    await events.saveGallery(_gallery(id: gallery));
    await events.deletePhoto(photos[1].id);
    all = await events.loadAll();
    expect(all.events.single.photo, isNotNull);
    expect(all.galleries.single.photos.map((p) => p.width), [900, 800]);

    // They go with what they belong to.
    await events.delete(.event, event);
    expect(await photoCount(), 2);
    await events.delete(.gallery, gallery);
    expect(await photoCount(), 0);
  });

  test('hands out both sizes, and says who may see them', () async {
    await events.saveEvent(_event());
    await events.saveGallery(_gallery(isPublished: false));
    var all = await events.loadAll();
    await addPhoto(.event, all.events.single.id);
    await addPhoto(.gallery, all.galleries.single.id);
    all = await events.loadAll();
    for (final (id, isPublished) in [
      (all.events.single.photo!.id, true),
      (all.galleries.single.photos.single.id, false),
    ]) {
      final large = (await events.photoFile(id, isSmall: false))!;
      expect(large.file, sampleJpeg());
      expect(large.isPublished, isPublished);
      final small = (await events.photoFile(id, isSmall: true))!;
      expect(small.file, _small);
      expect(small.isPublished, isPublished);
    }
  });

  test('says when something is not there', () async {
    for (final id in ['x', '\u0000', '00000000-0000-0000-0000-000000000000']) {
      for (final result in [
        await events.saveEvent(_event(id: id)),
        await events.saveGallery(_gallery(id: id)),
        await events.deletePhoto(id),
        for (final owner in PhotoOwner.values) ...[
          await events.delete(owner, id),
          await addPhoto(owner, id),
        ],
      ]) {
        expect(result.errorOrNull?.code, ApiErrorCode.notFound);
      }
      expect(await events.photoFile(id, isSmall: true), isNull);
    }
  });

  test('has room for only so many, also at the same moment', () async {
    await events.saveGallery(_gallery());
    final gallery = (await events.loadAll()).galleries.single.id;
    await fill(maxGalleryPhotos - 1, gallery);
    final results = await [
      for (var i = 0; i < 4; i++) addPhoto(.gallery, gallery),
    ].wait;
    expect(results.where((r) => r.isOk), hasLength(1));
    expect(
      results.map((r) => r.errorOrNull?.code).nonNulls,
      everyElement(ApiErrorCode.conflict),
    );
    expect(await photoCount(), maxGalleryPhotos);
  });

  test('a full venue still changes the photo of an event', () async {
    await events.saveGallery(_gallery());
    await events.saveEvent(_event());
    await events.saveEvent(_event(day: .utc(2027)));
    final all = await events.loadAll();
    await addPhoto(.event, all.events.first.id);
    await fill(maxVenuePhotos - 1, all.galleries.single.id);
    final change = await addPhoto(.event, all.events.first.id, width: 700);
    expect(change.isOk, isTrue);
    await fill(1, all.galleries.single.id); // More than there is room for.
    for (final event in all.events) {
      final more = await addPhoto(.event, event.id);
      expect(more.errorOrNull?.code, ApiErrorCode.conflict);
    }
    expect((await events.loadAll()).events.first.photo!.width, 700);
  });

  test('has room for only so many events and galleries', () async {
    await pool.execute('''
INSERT INTO venue_events (title, day, starts_at, is_published)
SELECT '{"en": "x"}', '2026-01-01', 0, false
FROM generate_series(2, $maxEvents)''');
    await pool.execute('''
INSERT INTO galleries (title, is_published)
SELECT '{"en": "x"}', false FROM generate_series(2, $maxGalleries)''');
    // Several at the same moment, for one place.
    for (final save in [
      () => events.saveEvent(_event()),
      () => events.saveGallery(_gallery()),
    ]) {
      final results = await [for (var i = 0; i < 4; i++) save()].wait;
      expect(results.where((r) => r.isOk), hasLength(1));
      expect(
        results.map((r) => r.errorOrNull?.code).nonNulls,
        everyElement(ApiErrorCode.conflict),
      );
    }
    final first = (await events.loadAll()).events.first.id;
    expect((await events.saveEvent(_event(id: first))).isOk, isTrue);
  });

  test('the database refuses bad rows', () async {
    await events.saveGallery(_gallery());
    await events.saveEvent(_event());
    final all = await events.loadAll();
    final event = "'${all.events.single.id}'";
    final gallery = "'${all.galleries.single.id}'";
    Future<void> photo(String values) => pool.execute(
      'INSERT INTO photos '
      '(event_id, gallery_id, width, height, file, small_file) '
      'VALUES ($values)',
    );
    const tooLarge = "repeat('x', ${maxSmallPhotoBytes + 1})::bytea";
    await photo("$event, NULL, 1, 1, 'x', 'x'");
    for (final values in [
      "$event, NULL, 1, 1, 'x', 'x'", // A second one.
      "NULL, NULL, 1, 1, 'x', 'x'",
      "$event, $gallery, 1, 1, 'x', 'x'",
      "NULL, $gallery, 0, 1, 'x', 'x'",
      "NULL, $gallery, 1, 0, 'x', 'x'",
      "NULL, $gallery, 1, 1, '', 'x'",
      "NULL, $gallery, 1, 1, 'x', ''",
      "NULL, $gallery, 1, 1, repeat('x', ${maxPhotoBytes + 1})::bytea, 'x'",
      "NULL, $gallery, 1, 1, 'x', $tooLarge",
    ]) {
      await expectLater(photo(values), throwsA(anything), reason: values);
    }
    for (final values in [
      "'{}', '2026-01-01', 0, NULL",
      "'{\"en\": \"x\"}', '1999-01-01', 0, NULL",
      "'{\"en\": \"x\"}', '2026-01-01', 1440, NULL",
      "'{\"en\": \"x\"}', '2026-01-01', 0, -1",
    ]) {
      await expectLater(
        pool.execute(
          'INSERT INTO venue_events '
          '(title, day, starts_at, ends_at, is_published) '
          'VALUES ($values, true)',
        ),
        throwsA(anything),
        reason: values,
      );
    }
  });

  test('takes the largest photo', () async {
    await events.saveGallery(_gallery());
    final id = (await events.loadAll()).galleries.single.id;
    final file = Uint8List(maxPhotoBytes);
    final result = await events.addPhoto(
      .gallery,
      id,
      photo: (file: file, width: 1600, height: 1600),
      small: Uint8List(maxSmallPhotoBytes),
    );
    expect(result.isOk, isTrue);
  });

  test('adding events keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    final files = Directory('migrations').listSync().whereType<File>();
    String name(File file) => file.uri.pathSegments.last;
    final added = files
        .map(name)
        .singleWhere(RegExp(r'^\d+_events\.sql$').hasMatch);
    for (final file in files) {
      if (name(file).compareTo(added) < 0) {
        file.copySync('${old.path}/${name(file)}');
      }
    }
    final before = await open(url, migrations: old);
    final menu = await insertOldMenu(url);
    await before.close();

    final after = await open(url);
    addTearDown(after.close);
    expect(await after.menu.load(), menu);
    expect((await after.events.loadAll()).events, isEmpty);
  });
}

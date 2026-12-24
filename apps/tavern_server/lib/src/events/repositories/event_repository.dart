import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import '../services/jpeg.dart';

/// What a photo can belong to.
enum PhotoOwner {
  /// An event, which has at most one photo.
  event('venue_events', 'event_id'),

  /// A gallery.
  gallery('galleries', 'gallery_id');

  const PhotoOwner(this._table, this._column);

  final String _table;
  final String _column;
}

/// Reads and changes the venue's events, galleries and photos in Postgres.
class EventRepository(final Pool<void> _database) {
  /// Every event and gallery, for admins.
  Future<EventsDto> loadAll() => _load();

  /// What is published. Without events from before [since], and without
  /// galleries that have no photos.
  Future<EventsDto> loadPublished({required DateTime since}) =>
      _load(since: since);

  Future<EventsDto> _load({DateTime? since}) => _database.runTx(
    settings: TransactionSettings(
      isolationLevel: .repeatableRead,
      accessMode: .readOnly,
    ),
    (tx) async {
      final parameters = {'since': ?since};
      final events = await tx.execute(
        Sql.named('''
SELECT e.id::text, title::jsonb, description::jsonb, day, starts_at, ends_at,
  is_published, p.id::text, width, height
FROM venue_events e LEFT JOIN photos p ON p.event_id = e.id
${since == null ? '' : 'WHERE is_published AND day >= @since:date'}
ORDER BY day, starts_at, e.id'''),
        parameters: parameters,
      );
      final galleries = await tx.execute('''
SELECT id::text, title::jsonb, is_published FROM galleries
${since == null ? '' : 'WHERE is_published'}
ORDER BY position DESC''');
      final photos = await tx.execute('''
SELECT gallery_id::text, id::text, width, height FROM photos
WHERE gallery_id IS NOT NULL ORDER BY position''');
      final photosOf = <String, List<PhotoDto>>{};
      for (final row in photos) {
        (photosOf[row[0]! as String] ??= []).add(_photo(row, 1));
      }
      return EventsDto(
        events: [
          for (final row in events)
            EventDto(
              id: row[0]! as String,
              title: _text(row[1]!),
              description: row[2] == null ? null : _text(row[2]!),
              time: EventTime(
                day: row[3]! as DateTime,
                startsAt: row[4]! as int,
                endsAt: row[5] as int?,
              ),
              isPublished: row[6]! as bool,
              photo: row[7] == null ? null : _photo(row, 7),
            ),
        ],
        galleries: [
          for (final row in galleries)
            if (photosOf[row[0]] case final photos
                when photos != null || since == null)
              GalleryDto(
                id: row[0]! as String,
                title: _text(row[1]!),
                photos: photos ?? const [],
                isPublished: row[2]! as bool,
              ),
        ],
      );
    },
  );

  /// Adds or changes an event.
  Future<ApiResult<void>> saveEvent(SaveEventRequest event) => _save(
    event.id,
    table: 'venue_events',
    insert: '''
INSERT INTO venue_events
  (title, description, day, starts_at, ends_at, is_published)
SELECT @title:jsonb, @description:jsonb, @day:date, @starts:int4, @ends:int4,
  @published:boolean
WHERE (SELECT count(*) FROM venue_events) < $maxEvents''',
    update: '''
UPDATE venue_events SET title = @title:jsonb, description = @description:jsonb,
  day = @day:date, starts_at = @starts:int4, ends_at = @ends:int4,
  is_published = @published:boolean
WHERE id = @id:uuid''',
    {
      'title': event.title.toJson(),
      'description': event.description?.toJson(),
      'day': event.time.day,
      'starts': event.time.startsAt,
      'ends': event.time.endsAt,
      'published': event.isPublished,
    },
  );

  /// Adds or changes a gallery.
  Future<ApiResult<void>> saveGallery(SaveGalleryRequest gallery) => _save(
    gallery.id,
    table: 'galleries',
    insert: '''
INSERT INTO galleries (title, is_published)
SELECT @title:jsonb, @published:boolean
WHERE (SELECT count(*) FROM galleries) < $maxGalleries''',
    update: '''
UPDATE galleries SET title = @title:jsonb, is_published = @published:boolean
WHERE id = @id:uuid''',
    {'title': gallery.title.toJson(), 'published': gallery.isPublished},
  );

  Future<ApiResult<void>> _save(
    String? id,
    Map<String, Object?> values, {
    required String table,
    required String insert,
    required String update,
  }) async {
    if (id != null && !isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.runTx((tx) async {
      if (id == null) {
        // One at a time, or two could both take the last place.
        await tx.execute('LOCK TABLE $table IN SHARE ROW EXCLUSIVE MODE');
      }
      return await tx.execute(
        Sql.named(id == null ? insert : update),
        parameters: {...values, 'id': ?id},
      );
    });
    return result.affectedRows > 0
        ? const Ok(null)
        : Err(id == null ? _full : _notFound);
  }

  /// Removes an event or a gallery, with its photos.
  Future<ApiResult<void>> delete(PhotoOwner owner, String id) =>
      _delete(owner._table, id);

  /// Removes a photo.
  Future<ApiResult<void>> deletePhoto(String id) => _delete('photos', id);

  Future<ApiResult<void>> _delete(String table, String id) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.execute(
      Sql.named('DELETE FROM $table WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
  }

  /// Adds a photo to the event or gallery called [id]. An event loses the one
  /// that it had.
  Future<ApiResult<void>> addPhoto(
    PhotoOwner owner,
    String id, {
    required Jpeg photo,
    required Uint8List small,
  }) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      // The owner first, as when it is deleted, or the two could wait for each
      // other.
      final found = await tx.execute(
        Sql.named('SELECT FROM ${owner._table} WHERE id = @id:uuid FOR UPDATE'),
        parameters: {'id': id},
      );
      if (found.isEmpty) {
        return Err(_notFound);
      }
      // One at a time, or two could both take the last place.
      await tx.execute('LOCK TABLE photos IN SHARE ROW EXCLUSIVE MODE');
      if (owner == .event) {
        await tx.execute(
          Sql.named('DELETE FROM photos WHERE event_id = @id:uuid'),
          parameters: {'id': id},
        );
      }
      final added = await tx.execute(
        Sql.named('''
INSERT INTO photos (${owner._column}, width, height, file, small_file)
SELECT @id:uuid, @width:int4, @height:int4, @file:bytea, @small:bytea
WHERE (SELECT count(*) FROM photos) < $maxVenuePhotos
  AND (SELECT count(*) FROM photos WHERE gallery_id = @id:uuid)
    < $maxGalleryPhotos'''),
        parameters: {
          'id': id,
          'width': photo.width,
          'height': photo.height,
          'file': photo.file,
          'small': small,
        },
      );
      if (added.affectedRows == 0) {
        await tx.rollback(); // The event keeps the photo that it had.
        return Err(_full);
      }
      return const Ok(null);
    });
  }

  /// The file of the photo called [id], and whether guests can see it. `null` if
  /// there is no such photo.
  Future<({Uint8List file, bool isPublished})?> photoFile(
    String id, {
    required bool isSmall,
  }) async {
    if (!isUuid(id)) {
      return null;
    }
    final rows = await _database.execute(
      Sql.named('''
SELECT ${isSmall ? 'small_file' : 'file'},
  coalesce(e.is_published, g.is_published)
FROM photos p
  LEFT JOIN venue_events e ON e.id = p.event_id
  LEFT JOIN galleries g ON g.id = p.gallery_id
WHERE p.id = @id:uuid'''),
      parameters: {'id': id},
    );
    return switch (rows.firstOrNull) {
      null => null,
      final row => (file: row[0]! as Uint8List, isPublished: row[1]! as bool),
    };
  }
}

LocalizedText _text(Object json) =>
    LocalizedText.fromJson(json as Map<String, Object?>);

PhotoDto _photo(ResultRow row, int first) => PhotoDto(
  id: row[first]! as String,
  width: row[first + 1]! as int,
  height: row[first + 2]! as int,
);

final _notFound = ApiError(code: .notFound, message: 'It is no longer there.');
final _full = ApiError(
  code: .conflict,
  message: 'There is no room for more. Delete something first.',
);

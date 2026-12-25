import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'tables.dart';

/// A song, as a guest typed it.
@immutable
class SongDto({
  required final String title,

  /// Who plays or sings it, or `null` if the guest did not say.
  final String? artist,
}) {
  this {
    for (final (name, text) in [('title', title), ('artist', artist)]) {
      if (text != null && normalizeSongText(text) != text) {
        throw ArgumentError.value(text, name, 'Expected one short line.');
      }
    }
  }

  /// Decodes a [SongDto] from JSON.
  factory SongDto.fromJson(Map<String, Object?> json) =>
      SongDto(title: field(json, 'title'), artist: field(json, 'artist'));

  /// Serializes this song to JSON.
  Map<String, Object?> toJson() => {'title': title, 'artist': ?artist};

  @override
  bool operator ==(Object other) =>
      other is SongDto && other.title == title && other.artist == artist;

  @override
  int get hashCode => Object.hash(title, artist);
}

/// Asks the staff to play a song.
@immutable
class const RequestSongRequest({
  /// From the QR code on the table.
  required final TableCode tableCode,
  required final SongDto song,

  /// What the guest read in the venue, if it wants a code.
  final VenueCode? venueCode,
}) {
  /// Decodes a [RequestSongRequest] from JSON.
  factory RequestSongRequest.fromJson(Map<String, Object?> json) =>
      RequestSongRequest(
        tableCode: TableCode.fromJson(json['tableCode']),
        song: SongDto.fromJson(field(json, 'song')),
        venueCode: switch (json['venueCode']) {
          null => null,
          final code => VenueCode.fromJson(code),
        },
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tableCode': tableCode.toJson(),
    'song': song.toJson(),
    'venueCode': ?venueCode?.toJson(),
  };
}

/// Asks what became of the songs that a guest's table wanted.
@immutable
class const MySongsRequest(final TableCode tableCode) {
  /// Decodes a [MySongsRequest] from JSON.
  factory MySongsRequest.fromJson(Map<String, Object?> json) =>
      MySongsRequest(TableCode.fromJson(json['tableCode']));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'tableCode': tableCode.toJson()};
}

/// A song that a table asked for, as its guests see it.
@immutable
class const MySongDto({
  required final SongDto song,
  required final SongRequestStatus status,
}) {
  /// Decodes a [MySongDto] from JSON.
  factory MySongDto.fromJson(Map<String, Object?> json) => MySongDto(
    song: SongDto.fromJson(field(json, 'song')),
    status: SongRequestStatus.fromName(field(json, 'status')),
  );

  /// Serializes this song to JSON.
  Map<String, Object?> toJson() => {
    'song': song.toJson(),
    'status': status.name,
  };

  @override
  bool operator ==(Object other) =>
      other is MySongDto && other.song == song && other.status == status;

  @override
  int get hashCode => Object.hash(song, status);
}

/// What one table has asked for within [songRequestLifetime].
@immutable
class MySongsDto(List<MySongDto> songs) {
  /// Decodes a [MySongsDto] from JSON.
  factory MySongsDto.fromJson(Map<String, Object?> json) =>
      MySongsDto(listField(json, 'songs', MySongDto.fromJson));

  /// Newest first.
  final List<MySongDto> songs = List.unmodifiable(songs);

  /// Serializes these songs to JSON.
  Map<String, Object?> toJson() => {
    'songs': [for (final song in songs) song.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is MySongsDto && listEquals(other.songs, songs);

  @override
  int get hashCode => Object.hashAll(songs);
}

/// A song that a table asked for, as staff see it.
@immutable
class const SongRequestDto({
  required final String id,
  required final SongDto song,
  required final SongRequestStatus status,

  /// The table as it is called now.
  required final GuestTableDto table,
  required final DateTime requestedAt,
}) {
  /// Decodes a [SongRequestDto] from JSON.
  factory SongRequestDto.fromJson(Map<String, Object?> json) => SongRequestDto(
    id: field(json, 'id'),
    song: SongDto.fromJson(field(json, 'song')),
    status: SongRequestStatus.fromName(field(json, 'status')),
    table: GuestTableDto.fromJson(field(json, 'table')),
    requestedAt:
        DateTime.tryParse(field(json, 'requestedAt')) ??
        (throw ArgumentError.value(
          json['requestedAt'],
          'requestedAt',
          'Expected a time.',
        )),
  );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'song': song.toJson(),
    'status': status.name,
    'table': table.toJson(),
    'requestedAt': requestedAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is SongRequestDto &&
      other.id == id &&
      other.song == song &&
      other.status == status &&
      other.table == table &&
      other.requestedAt.isAtSameMomentAs(requestedAt);

  @override
  int get hashCode => Object.hash(id, song, status, table);
}

/// What all tables have asked for within [songRequestLifetime].
@immutable
class SongRequestListDto(List<SongRequestDto> requests) {
  /// Decodes a [SongRequestListDto] from JSON.
  factory SongRequestListDto.fromJson(Map<String, Object?> json) =>
      SongRequestListDto(listField(json, 'requests', SongRequestDto.fromJson));

  /// Oldest first.
  final List<SongRequestDto> requests = List.unmodifiable(requests);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'requests': [for (final request in requests) request.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is SongRequestListDto && listEquals(other.requests, requests);

  @override
  int get hashCode => Object.hashAll(requests);
}

/// Says what becomes of a song. Staff can also take that back, with
/// [SongRequestStatus.waiting].
@immutable
class const SetSongStatusRequest({
  required final String id,
  required final SongRequestStatus status,
}) {
  /// Decodes a [SetSongStatusRequest] from JSON.
  factory SetSongStatusRequest.fromJson(Map<String, Object?> json) =>
      SetSongStatusRequest(
        id: field(json, 'id'),
        status: SongRequestStatus.fromName(field(json, 'status')),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'status': status.name};
}

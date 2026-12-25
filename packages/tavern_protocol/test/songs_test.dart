import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

void main() {
  final song = SongDto(title: 'Example Song', artist: 'The Examples');
  final request = SongRequestDto(
    id: 'a',
    song: song,
    status: .waiting,
    table: const GuestTableDto(name: '12', zone: 'Terrace'),
    requestedAt: DateTime.utc(2026, 6, 17, 20),
  );
  Map<String, Object?> wire(Map<String, Object?> json) =>
      jsonDecode(jsonEncode(json)) as Map<String, Object?>;
  Matcher names(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  test('what guests see survives the wire', () {
    final songs = MySongsDto([
      MySongDto(song: song, status: .played),
      MySongDto(
        song: SongDto(title: 'Another'),
        status: .waiting,
      ),
    ]);
    expect(MySongsDto.fromJson(wire(songs.toJson())), songs);
    expect(songs, isNot(MySongsDto(songs.songs.reversed.toList())));
  });

  test('what staff see survives the wire', () {
    final list = SongRequestListDto([request]);
    expect(SongRequestListDto.fromJson(wire(list.toJson())), list);
    expect(list, isNot(SongRequestListDto(const [])));
  });

  test('requests survive the wire', () {
    final table = TableCode.random();
    for (final code in [null, VenueCode('7KQ4')]) {
      final sent = RequestSongRequest(
        tableCode: table,
        song: song,
        venueCode: code,
      );
      final got = RequestSongRequest.fromJson(wire(sent.toJson()));
      expect((got.tableCode, got.song, got.venueCode), (table, song, code));
    }
    final mine = MySongsRequest.fromJson(wire(MySongsRequest(table).toJson()));
    expect(mine.tableCode, table);
    const status = SetSongStatusRequest(id: 'a', status: .declined);
    final got = SetSongStatusRequest.fromJson(wire(status.toJson()));
    expect((got.id, got.status), ('a', SongRequestStatus.declined));
  });

  test('names the bad field', () {
    for (final (field, value) in [
      ('title', null),
      ('title', ' '),
      ('title', ' Example'), // Only as it is stored.
      ('title', 'x' * 81),
      ('artist', 'a\nb'),
      ('artist', 7),
    ]) {
      expect(
        () => SongDto.fromJson({...song.toJson(), field: value}),
        names(field),
      );
    }
    for (final (field, value) in [
      ('id', null),
      ('status', 'skipped'),
      ('requestedAt', 'today'),
    ]) {
      expect(
        () => SongRequestDto.fromJson({...request.toJson(), field: value}),
        names(field),
      );
    }
    expect(
      () => RequestSongRequest.fromJson({
        'tableCode': TableCode.random().toJson(),
        'song': song.toJson(),
        'venueCode': '0000',
      }),
      names('venueCode'),
    );
  });
}

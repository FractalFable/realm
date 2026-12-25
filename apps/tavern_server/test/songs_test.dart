import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show ServerException;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late TableDto table;
  Future<TableDto> addTable(String name) async {
    await venue.boss.call(
      saveTable,
      SaveTableRequest(id: null, name: name, zone: null),
    );
    final all = await venue.boss.call(getTables, _none);
    return all.valueOrNull!.tables.firstWhere((table) => table.name == name);
  }

  Future<void> open({bool venueCode = false}) async {
    venue = await openVenue(postgres, venueCode: venueCode);
    table = await addTable('12');
  }

  Future<ApiResult<void>> ask(
    String title, {
    String? artist,
    TableCode? at,
    VenueCode? code,
  }) => venue.guest.call(
    requestSong,
    RequestSongRequest(
      tableCode: at ?? table.code,
      song: SongDto(title: title, artist: artist),
      venueCode: code,
    ),
  );
  Future<ApiResult<MySongsDto>> mine([TableCode? code]) =>
      venue.guest.call(getMySongs, MySongsRequest(code ?? table.code));
  Future<List<SongRequestDto>> all() async =>
      (await venue.waiter.call(getSongRequests, _none)).valueOrNull!.requests;
  Future<ApiResult<void>> decide(String id, SongRequestStatus status) => venue
      .waiter
      .call(setSongStatus, SetSongStatusRequest(id: id, status: status));
  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);
  Future<List<List<Object?>>> run(String sql) async {
    final pool = openDatabase(venue.databaseUrl);
    try {
      return await pool.execute(sql);
    } finally {
      await pool.close();
    }
  }

  test('a guest asks, and hears what staff decide', () async {
    await open();
    expect((await mine()).valueOrNull, MySongsDto(const []));
    expect((await ask('First', artist: 'The Examples')).isOk, isTrue);
    expect((await ask('Second')).isOk, isTrue);
    final [first, second] = await all();
    expect(first.song, SongDto(title: 'First', artist: 'The Examples'));
    expect(first.table, const GuestTableDto(name: '12', zone: null));
    expect(first.status, SongRequestStatus.waiting);

    expect((await decide(first.id, .played)).isOk, isTrue);
    expect((await decide(second.id, .declined)).isOk, isTrue);
    expect((await mine()).valueOrNull!.songs, [
      MySongDto(song: second.song, status: .declined),
      MySongDto(song: first.song, status: .played),
    ]);
    // A wrong tap can be taken back.
    expect((await decide(first.id, .waiting)).isOk, isTrue);
    expect((await all()).first, first);
    final other = await addTable('13');
    expect((await mine(other.code)).valueOrNull, MySongsDto(const []));
  });

  test('a table cannot wait for the same song twice, or for many', () async {
    await open();
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) ask('Šank', artist: 'Čuk'),
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    expect((await ask('ŠANK', artist: 'čUK')).isOk, isTrue);
    expect(await all(), hasLength(1));
    expect((await ask('Šank')).isOk, isTrue); // Perhaps by somebody else.
    expect((await ask('Third')).isOk, isTrue);
    final refused = await ask('Fourth');
    expectCode(refused, .conflict);
    expect(refused.errorOrNull!.fieldErrors, {'song': 'tooMany'});
    expect((await ask('Third')).isOk, isTrue);

    final other = await addTable('13');
    expect((await ask('Fourth', at: other.code)).isOk, isTrue);
    await decide((await all()).first.id, .played);
    expect((await ask('Fourth')).isOk, isTrue);
    // Staff can still take back what they decided.
    final played = (await all()).first;
    expect((await decide(played.id, .waiting)).isOk, isTrue);
    expect(
      (await mine()).valueOrNull!.songs.map((song) => song.status),
      List.filled(4, SongRequestStatus.waiting),
    );
  });

  test('the limit holds when many ask at once', () async {
    await open();
    final results = await Future.wait([
      for (var i = 0; i < 8; i++) ask('Song $i'),
    ]);
    expect(results.where((result) => result.isOk), hasLength(3));
    expect(await all(), hasLength(3));
  });

  test('old requests no longer count', () async {
    await open();
    for (final title in ['A', 'B', 'C']) {
      await ask(title);
    }
    final old = (await all()).first;
    await run(
      "UPDATE song_requests SET requested_at = now() - interval '7 hours'",
    );
    expect(await all(), isEmpty);
    expect((await mine()).valueOrNull, MySongsDto(const []));
    expectCode(await decide(old.id, .played), .notFound);
    expect((await ask('A')).isOk, isTrue);
    expect((await all()).single.id, isNot(old.id));
    // The others are gone, and not only out of sight.
    expect(await run('SELECT title FROM song_requests'), [
      ['A'],
    ]);
  });

  test('a full pub can ask at once from one address', () async {
    await open();
    for (var tens = 0; tens < 20; tens++) {
      final results = await Future.wait([
        for (var i = 0; i < 10; i++) ask('Same', at: .random()),
      ]);
      for (final result in results) {
        expectCode(result, .notFound);
      }
    }
  });

  test('one table can only ask so often', () async {
    await open();
    final results = [for (var i = 0; i < 11; i++) await ask('Same')];
    expect(results.take(10).every((result) => result.isOk), isTrue);
    expectCode(results.last, .rateLimited);
  });

  test('an unknown table or song is not there', () async {
    await open();
    expectCode(await ask('A', at: .random()), .notFound);
    expectCode(await mine(.random()), .notFound);
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await decide(id, .played), .notFound);
    }
  });

  test('guests do not see or decide about the songs of others', () async {
    await open();
    await ask('A');
    final before = await all();
    expectCode(await venue.guest.call(getSongRequests, _none), .unauthorized);
    expectCode(
      await venue.guest.call(
        setSongStatus,
        SetSongStatusRequest(id: before.single.id, status: .played),
      ),
      .unauthorized,
    );
    expect(await all(), before);
  });

  test('needs the code of the venue, if it has one', () async {
    await open(venueCode: true);
    final code = (await venue.waiter.call(
      getVenueCode,
      _none,
    )).valueOrNull!.code;
    void expectRefusal(ApiResult<void> result, String why) =>
        expect(result.errorOrNull?.fieldErrors, {'venueCode': why});
    expectRefusal(await ask('A'), 'missing');
    expectRefusal(await ask('A', code: .random(other: code)), 'wrong');
    expect(await all(), isEmpty);
    expect((await ask('A', code: code)).isOk, isTrue);
    // It arrived, so sending it again is fine, whatever the code is by now.
    await venue.waiter.call(renewVenueCode, _none);
    expect((await ask('A', code: code)).isOk, isTrue);
    expect(await all(), hasLength(1));
  });

  test('wrong codes for songs count for orders too', () async {
    await open(venueCode: true);
    final code = (await venue.waiter.call(
      getVenueCode,
      _none,
    )).valueOrNull!.code;
    for (var i = 0; i < 10; i++) {
      await ask('A', code: .random(other: code));
    }
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    final item = menu.categories.expand((c) => c.items).first;
    final order = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: table.code,
        venueCode: code,
        token: .random(),
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price,
      ),
    );
    expect(order.errorOrNull?.fieldErrors, {'venueCode': 'blocked'});
  });

  test('tells the staff at once, but only when something changed', () async {
    await open();
    final socket = await venue.waiter.listen();
    final heard = socket
        .map((text) => (jsonDecode(text as String) as Map)['type'])
        .where((type) => type != LiveEvent.heartbeat)
        .takeWhile((type) => type != 'end')
        .toList();
    await ask('A');
    await ask('A');
    await ask('A', at: .random());
    final id = (await all()).single.id;
    await decide(id, .played);
    await decide(id, .played);
    venue.database.live.publish('end');
    expect(await heard, [songsChangedEvent, songsChangedEvent]);
    await socket.close();
  });

  test('is only there if the venue wants it', () async {
    venue = await openVenue(postgres, songRequests: false);
    expect((await venue.boss.download(getSongRequests.path)).status, 404);
  });

  test('songs go away with their table, and bad rows are refused', () async {
    await open();
    await ask('A');
    for (final values in ["'', NULL, 'waiting'", "'A', NULL, 'skipped'"]) {
      await expectLater(
        run(
          'INSERT INTO song_requests (table_id, title, artist, status) '
          "SELECT '${table.id}', $values",
        ),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '23514')),
      );
    }
    await venue.boss.call(deleteTable, TableIdRequest(table.id));
    expect(await all(), isEmpty);
  });

  test('adding them keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0029') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> migrated(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    await (await migrated(old)).close();
    final pool = openDatabase(url);
    addTearDown(pool.close);
    await pool.execute(
      "INSERT INTO venue_tables (name, code) VALUES ('12', 'AbCdEfGhIjKl')",
    );
    final after = await migrated(Directory('migrations'));
    addTearDown(after.close);
    final kept = (await after.tables.list()).tables.single;
    final asked = await after.songs.request(
      RequestSongRequest(
        tableCode: kept.code,
        song: SongDto(title: 'A'),
      ),
    );
    expect(asked.isOk, isTrue);
  });
}

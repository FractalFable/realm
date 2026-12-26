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
  late DateTime now;
  // In summer, the clock in London shows one hour more than UTC.
  final evening = DateTime.utc(2026, 6, 19, 19, 30);

  Future<void> open() async {
    now = DateTime.utc(2026, 6, 17, 11); // 12:00 there, a Wednesday.
    venue = await openVenue(postgres, clock: () => now);
  }

  RequestReservationRequest wish({
    OrderToken? token,
    DateTime? at,
    String name = 'Ana Example',
    String? note,
  }) => RequestReservationRequest(
    token: token ?? .random(),
    at: at ?? evening,
    guests: 4,
    name: name,
    phone: '+15550100123',
    note: note,
  );
  // Not through HTTP, which allows only a few in a minute.
  Future<ApiResult<MyReservationDto>> ask(
    RequestReservationRequest request,
  ) async => await (await venue.database.reservations(
    'Europe/London',
    clock: () => now,
  )).request(request);
  Future<ReservationListDto> list() async =>
      (await venue.waiter.call(getReservations, _none)).valueOrNull!;
  Future<List<MyReservationDto>> mine(List<OrderToken> tokens) async =>
      (await venue.guest.call(
        getMyReservations,
        MyReservationsRequest(tokens),
      )).valueOrNull!.reservations;
  Future<ApiResult<void>> answer(
    String id,
    ReservationStatus status, [
    String? tableId,
  ]) => venue.waiter.call(
    answerReservation,
    AnswerReservationRequest(id: id, status: status, tableId: tableId),
  );
  Future<ApiResult<MyReservationDto>> cancel(OrderToken token) =>
      venue.guest.call(cancelReservation, CancelReservationRequest(token));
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

  Future<String> addTable(String name) async {
    await venue.boss.call(
      saveTable,
      SaveTableRequest(id: null, name: name, zone: 'Terrace'),
    );
    return (await list()).tables.firstWhere((t) => t.table.name == name).id;
  }

  test('a guest asks, staff keep a table, and the guests come', () async {
    await open();
    final table = await addTable('12');
    final token = OrderToken.random();
    final asked = await venue.guest.call(
      requestReservation,
      wish(token: token, note: 'By the window'),
    );
    final waiting = MyReservationDto(
      token: token,
      at: evening,
      guests: 4,
      status: .requested,
    );
    expect(asked.valueOrNull, waiting);
    expect(await mine([.random(), token]), [waiting]);

    final all = await list();
    expect(all.now, DateTime.utc(2026, 6, 17, 12));
    final reservation = all.reservations.single;
    expect(
      reservation,
      ReservationDto(
        id: reservation.id,
        at: evening,
        guests: 4,
        name: 'Ana Example',
        phone: '+15550100123',
        note: 'By the window',
        status: .requested,
        tableId: null,
      ),
    );

    expectCode(await answer(reservation.id, .arrived), .conflict);
    expect((await answer(reservation.id, .accepted, table)).isOk, isTrue);
    expect((await mine([token])).single.status, ReservationStatus.accepted);
    expect((await list()).reservations.single.tableId, table);
    expect((await answer(reservation.id, .arrived, table)).isOk, isTrue);
    expectCode(await cancel(token), .conflict);
    // A table that staff decline is free again, whatever the app says.
    expect((await answer(reservation.id, .declined, table)).isOk, isTrue);
    expect((await list()).reservations.single.tableId, isNull);
    expectCode(await cancel(token), .conflict);
  });

  test('sending a wish twice is one wish', () async {
    await open();
    final request = wish();
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) ask(request),
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    expect((await list()).reservations, hasLength(1));
    // The answer got lost, and by now it is too late to ask.
    now = DateTime.utc(2026, 6, 19, 18, 20);
    expect((await ask(request)).isOk, isTrue);
    expectCode(await ask(wish()), .conflict);
  });

  test('a token can be used again once its reservation is gone', () async {
    await open();
    final request = wish(at: DateTime.utc(2026, 8, 1, 19));
    await ask(request);
    await answer((await list()).reservations.single.id, .declined);
    now = now.add(const Duration(days: 8)); // And nobody has cleaned up.
    expect(
      (await ask(request)).valueOrNull?.status,
      ReservationStatus.requested,
    );
    expect((await list()).reservations, hasLength(1));
  });

  test('a guest cancels once and for all', () async {
    await open();
    final table = await addTable('12');
    final token = OrderToken.random();
    await ask(wish(token: token));
    final id = (await list()).reservations.single.id;
    await answer(id, .accepted, table);
    for (var i = 0; i < 2; i++) {
      final result = await cancel(token);
      expect(result.valueOrNull?.status, ReservationStatus.cancelled);
    }
    expect((await list()).reservations.single.tableId, isNull);
    expectCode(await answer(id, .accepted), .conflict);
    expectCode(await cancel(.random()), .notFound);
  });

  test('guests can come only while the venue is open', () async {
    await open();
    await venue.database.venue.replace(
      readVenueFile(File('example/example_venue.json')),
    );
    final days = (await venue.guest.call(
      getReservationTimes,
      _none,
    )).valueOrNull!.days;
    expect(days.first.date, DateTime.utc(2026, 6, 17));
    expect(days.first.times.first, 13 * 60); // In an hour.
    expect(days[1].times.first, 10 * 60);
    expect(days[1].times.last, 22 * 60); // They close at 23:00.
    for (final (hour, minute, isFine) in [
      // On Fridays, from 10:00 to 14:00 and from 17:00 to 02:00.
      (13, 0, true),
      (13, 30, false),
      (23, 30, true),
      (9, 30, false),
      (19, 10, false),
    ]) {
      final at = DateTime.utc(2026, 6, 19, hour, minute);
      final result = await ask(wish(at: at));
      expect(
        result.errorOrNull?.fieldErrors,
        isFine ? isNull : {'at': 'unavailable'},
        reason: '$at',
      );
    }
  });

  test('only so many can wait, also when they ask at once', () async {
    await open();
    for (var i = 0; i < ReservationRepository.maxWaiting - 2; i++) {
      await ask(wish());
    }
    final results = await Future.wait([
      for (var i = 0; i < 5; i++) ask(wish()),
    ]);
    expect(results.where((result) => result.isOk), hasLength(2));
    final refused = results.firstWhere((result) => !result.isOk);
    expect(refused.errorOrNull!.fieldErrors, {'reservations': 'busy'});
    await answer((await list()).reservations.first.id, .declined);
    expect((await ask(wish())).isOk, isTrue);
  });

  test('forgets guests soon after', () async {
    await open();
    final (kept, declined) = (OrderToken.random(), OrderToken.random());
    final far = DateTime.utc(2026, 8, 1, 19);
    await ask(wish(name: 'Soon'));
    await ask(wish(token: kept, name: 'Kept', at: far));
    await ask(wish(token: declined, name: 'Declined', at: far));
    await answer((await list()).reservations.last.id, .accepted);
    final all = (await list()).reservations;
    await answer(all.firstWhere((r) => r.name == 'Declined').id, .declined);
    await answer(all.firstWhere((r) => r.name == 'Kept').id, .accepted);

    final service = await venue.database.reservations(
      'Europe/London',
      clock: () => now,
    );
    Future<Set<String>> stored() async => {
      for (final [name] in await run('SELECT name::text FROM reservations'))
        name! as String,
    };
    for (final (time, names) in [
      (DateTime.utc(2026, 6, 20, 18, 29), {'Soon', 'Kept', 'Declined'}),
      (DateTime.utc(2026, 6, 20, 18, 31), {'Kept', 'Declined'}),
      (DateTime.utc(2026, 6, 24, 11, 1), {'Kept'}),
      (DateTime.utc(2026, 8, 2, 18, 1), <String>{}),
    ]) {
      now = time;
      // Out of sight at once, also before somebody cleans up.
      final seen = {for (final r in (await list()).reservations) r.name};
      expect(seen, names, reason: '$time');
      await service.forgetOld();
      expect(await stored(), names, reason: '$time');
    }
    expect(await mine([kept, declined]), isEmpty);
  });

  test('only staff see them all and answer', () async {
    await open();
    await ask(wish());
    final before = await list();
    expectCode(await venue.guest.call(getReservations, _none), .unauthorized);
    expectCode(
      await venue.guest.call(
        answerReservation,
        AnswerReservationRequest(
          id: before.reservations.single.id,
          status: .accepted,
          tableId: null,
        ),
      ),
      .unauthorized,
    );
    expect(await list(), before);
  });

  test('an unknown reservation or table is not there', () async {
    await open();
    await ask(wish());
    final id = (await list()).reservations.single.id;
    for (final bad in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await answer(bad, .accepted), .notFound);
      final result = await answer(id, .accepted, bad);
      expect(result.errorOrNull?.fieldErrors, {'tableId': 'unknown'});
    }
    expect(
      (await list()).reservations.single.status,
      ReservationStatus.requested,
    );
    // Somebody may have deleted the table meanwhile.
    expect((await answer(id, .declined, 'x')).isOk, isTrue);
  });

  test('a reservation outlives its table', () async {
    await open();
    final table = await addTable('12');
    await ask(wish());
    await answer((await list()).reservations.single.id, .accepted, table);
    await venue.boss.call(deleteTable, TableIdRequest(table));
    final left = (await list()).reservations.single;
    expect((left.status, left.tableId), (ReservationStatus.accepted, null));
  });

  test('one address can only ask so often', () async {
    await open();
    final results = [
      for (var i = 0; i < 6; i++)
        await venue.guest.call(requestReservation, wish()),
    ];
    expect(results.take(5).every((result) => result.isOk), isTrue);
    expectCode(results.last, .rateLimited);
    final bad = await venue.guest.call(
      getMyReservations,
      MyReservationsRequest(const []),
    );
    expect(bad.isOk, isTrue);
  });

  test('tells the staff at once, but only when something changed', () async {
    await open();
    final socket = await venue.waiter.listen();
    final heard = socket
        .map((text) => (jsonDecode(text as String) as Map)['type'])
        .where((type) => type != LiveEvent.heartbeat)
        .takeWhile((type) => type != 'end')
        .toList();
    final request = wish();
    for (var i = 0; i < 2; i++) {
      await venue.guest.call(requestReservation, request);
    }
    final id = (await list()).reservations.single.id;
    for (var i = 0; i < 2; i++) {
      await answer(id, .accepted);
    }
    for (var i = 0; i < 2; i++) {
      await cancel(request.token);
    }
    // The socket belongs to the server's own database object.
    venue.database.live.publish('end');
    expect(await heard, List.filled(3, reservationsChangedEvent));
    await socket.close();
  });

  test('guests can ask only if the venue wants it', () async {
    venue = await openVenue(postgres, reservations: false);
    expect((await venue.guest.download(getReservationTimes.path)).status, 404);
    final bootstrap = await venue.guest.call(getVenueBootstrap, _none);
    expect(bootstrap.valueOrNull!.capabilities.reservationsEnabled, isFalse);
  });

  test('bad rows are refused', () async {
    await open();
    for (final (column, value) in [
      ('guests', '0'),
      ('name', "' '"),
      ('phone', "'ana'"),
      ('status', "'maybe'"),
      ('table_id', '(SELECT id FROM venue_tables)'),
    ]) {
      await addTable(column);
      await ask(wish());
      await expectLater(
        run(
          'UPDATE reservations SET $column = '
          '${value.replaceAll('tables)', "tables WHERE name = 'table_id')")}',
        ),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '23514')),
        reason: column,
      );
    }
  });

  test('adding them keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0035') < 0) {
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
    final reservations = await after.reservations('UTC', clock: () => evening);
    final asked = await reservations.request(
      wish(at: evening.add(const Duration(days: 1))),
    );
    expect(asked.isOk, isTrue);
    final all = await reservations.all();
    expect(all.tables.single.table.name, '12');
    expect(all.reservations, hasLength(1));
  });
}

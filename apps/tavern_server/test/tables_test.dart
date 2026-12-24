import 'dart:io';

import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'old_menu.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<ApiResult<void>> save(String name, {String? zone, String? id}) => venue
      .boss
      .call(saveTable, SaveTableRequest(id: id, name: name, zone: zone));
  Future<List<TableDto>> tables() async =>
      (await venue.boss.call(getTables, _none)).valueOrNull!.tables;
  Future<ApiResult<GuestTableDto>> find(TableCode code) =>
      venue.guest.call(findTable, FindTableRequest(code));
  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);

  test('a guest finds the table whose code they scanned', () async {
    expect((await save(' 7 ', zone: ' Terrace ')).isOk, isTrue);
    await save('8');
    final all = await tables();
    expect(all.map((table) => table.code).toSet(), hasLength(2));
    final terrace = all.singleWhere((table) => table.zone != null);
    expect(
      (await find(terrace.code)).valueOrNull,
      const GuestTableDto(name: '7', zone: 'Terrace'),
    );
    expectCode(await find(.random()), .notFound);
  });

  test('only admins see and change tables', () async {
    await save('1');
    final before = await tables();
    final id = before.single.id;
    final calls = <Future<ApiResult<Object?>> Function(Browser)>[
      (who) => who.call(getTables, _none),
      (who) => who.call(
        saveTable,
        const SaveTableRequest(id: null, name: '2', zone: null),
      ),
      (who) => who.call(
        saveFloorPlan,
        SavePlanRequest({id: const TableSpot(x: 0, y: 0)}),
      ),
      (who) => who.call(renewTableCode, TableIdRequest(id)),
      (who) => who.call(deleteTable, TableIdRequest(id)),
    ];
    for (final call in calls) {
      expectCode(await call(venue.guest), .unauthorized);
      expectCode(await call(venue.waiter), .forbidden);
    }
    expect(await tables(), before);
  });

  test('tables are sorted by zone and number', () async {
    for (final (name, zone) in [
      ('10', 'Zone 10'),
      ('2', 'Zone 2'),
      ('10', null),
      ('10', 'Zone 2'),
      ('9', null),
    ]) {
      await save(name, zone: zone);
    }
    expect(
      [for (final table in await tables()) (table.zone, table.name)],
      [
        (null, '9'),
        (null, '10'),
        ('Zone 2', '2'),
        ('Zone 2', '10'),
        ('Zone 10', '10'),
      ],
    );
  });

  test('renaming keeps the code, and a new code ends the old one', () async {
    await save('1');
    final old = (await tables()).single;
    await save('2', id: old.id, zone: 'Bar');
    final renamed = (await tables()).single;
    expect((renamed.name, renamed.zone, renamed.code), ('2', 'Bar', old.code));

    await venue.boss.call(renewTableCode, TableIdRequest(old.id));
    final renewed = (await tables()).single;
    expect(renewed.name, '2');
    expectCode(await find(old.code), .notFound);
    expect((await find(renewed.code)).isOk, isTrue);
  });

  test('the floor plan keeps where the tables are', () async {
    for (final name in ['1', '2', '3']) {
      await save(name);
    }
    final [one, two, three] = [for (final table in await tables()) table.id];
    Future<ApiResult<void>> put(Map<String, TableSpot?> spots) =>
        venue.boss.call(saveFloorPlan, SavePlanRequest(spots));
    Future<List<TableSpot?>> spots() async => [
      for (final table in await tables()) table.spot,
    ];
    const corner = TableSpot(x: 21, y: 13);
    const oval = TableSpot(x: 0, y: 0, width: 8, height: 2, shape: .round);
    expect(await spots(), [null, null, null]);
    expect((await put({one: corner, two: oval})).isOk, isTrue);
    expect(await spots(), [corner, oval, null]);

    // The rest stays, and so does the spot of a table that is renamed.
    expect((await put({two: null, three: corner})).isOk, isTrue);
    await save('1', id: one, zone: 'Bar');
    expect(await spots(), [null, corner, corner]);

    final off = await put({two: oval, three: const TableSpot(x: 22, y: 0)});
    expectCode(off, .validationFailed);
    expect(await spots(), [null, corner, corner]);

    // Someone else has deleted one meanwhile.
    await venue.boss.call(deleteTable, TableIdRequest(three));
    expect((await put({three: oval, 'x': oval, two: oval})).isOk, isTrue);
    expect(await spots(), [oval, corner]);
  });

  test(
    'two admins who save the plan at once do not block each other',
    () async {
      for (var i = 0; i < 12; i++) {
        await save('$i');
      }
      final ids = [for (final table in await tables()) table.id];
      TableSpot at(int x) => TableSpot(x: x, y: 0);
      final results = await Future.wait([
        for (var i = 0; i < 8; i++)
          venue.boss.call(
            saveFloorPlan,
            SavePlanRequest({
              for (final id in i.isEven ? ids : ids.reversed) id: at(i),
            }),
          ),
      ]);
      expect(results.every((result) => result.isOk), isTrue);
      // One of them won, for every table.
      expect({for (final table in await tables()) table.spot}, hasLength(1));
    },
  );

  test('a deleted table is gone', () async {
    await save('1');
    final table = (await tables()).single;
    await venue.boss.call(deleteTable, TableIdRequest(table.id));
    expect(await tables(), isEmpty);
    expectCode(await find(table.code), .notFound);
    expectCode(
      await venue.boss.call(deleteTable, TableIdRequest(table.id)),
      .notFound,
    );
  });

  test('a name is used once in each zone', () async {
    await save('1');
    await save('1', zone: 'Bar');
    for (final zone in [null, 'Bar']) {
      final again = await save('1', zone: zone);
      expectCode(again, .conflict);
      expect(again.errorOrNull!.fieldErrors, {'name': 'taken'});
    }
    final inBar = (await tables()).last;
    expectCode(await save('1', id: inBar.id), .conflict);
    expect((await save('1', id: inBar.id, zone: 'Bar')).isOk, isTrue);
  });

  test('refuses bad input', () async {
    final result = await save(' ', zone: 'x' * 41);
    expectCode(result, .validationFailed);
    expect(result.errorOrNull!.fieldErrors, {
      'name': 'invalid',
      'zone': 'invalid',
    });
    for (final id in ['x', '\u0000', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await save('1', id: id), .notFound);
      expectCode(
        await venue.boss.call(renewTableCode, TableIdRequest(id)),
        .notFound,
      );
    }
    expect(await tables(), isEmpty);
  });

  test('adding the tables keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0004') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> open(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    final before = await open(old);
    final menu = await insertOldMenu(url);
    await before.close();

    final after = await open(Directory('migrations'));
    addTearDown(after.close);
    expect(await after.menu.load(), menu);
    expect((await after.tables.list()).tables, isEmpty);
  });

  test('tables from before the floor plan are not on it', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0017') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    final pool = openDatabase(url);
    addTearDown(pool.close);
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    await migrate(pool, [auth, MigrationSource.fromDirectory('tavern', old)]);
    await pool.execute(
      "INSERT INTO venue_tables (name, code) VALUES ('1', 'AbCdEfGhIjKl')",
    );
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('tavern', Directory('migrations')),
    ]);
    final table = (await TableRepository(pool).list()).tables.single;
    expect((table.name, table.spot), ('1', null));
  });

  test('the database refuses a spot that is not on the plan', () async {
    await save('1');
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    Future<void> set(String values) => pool.execute(
      'UPDATE venue_tables SET (plan_x, plan_y, plan_width, plan_height, '
      'plan_shape) = ($values)',
    );
    await set("22, 14, 2, 2, 'round'");
    for (final values in [
      "0, 0, 1, 2, 'round'",
      "0, 0, 2, 9, 'round'",
      "-1, 0, 2, 2, 'round'",
      "23, 0, 2, 2, 'round'",
      "0, 15, 2, 2, 'round'",
      "0, 0, 2, 2, 'star'",
      '0, 0, 2, 2, NULL',
    ]) {
      await expectLater(set(values), throwsA(anything), reason: values);
    }
  });

  test('the database refuses bad rows', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    for (final values in [
      "(' ', NULL, 'AbCdEfGhIjKl')",
      "('1', '', 'AbCdEfGhIjKl')",
      "('1', NULL, 'short')",
      "('1', NULL, '123456789012')",
    ]) {
      await expectLater(
        pool.execute(
          'INSERT INTO venue_tables (name, zone, code) VALUES $values',
        ),
        throwsA(anything),
        reason: values,
      );
    }
  });
}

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
      SaveTableRequest(id: null, name: name, zone: 'Terrace'),
    );
    final all = await venue.boss.call(getTables, _none);
    return all.valueOrNull!.tables.firstWhere((table) => table.name == name);
  }

  setUp(() async {
    venue = await openVenue(postgres);
    table = await addTable('12');
  });

  Future<ApiResult<void>> call(TableCallKind kind, {TableCode? code}) =>
      venue.guest.call(
        callStaff,
        CallStaffRequest(tableCode: code ?? table.code, kind: kind),
      );
  Future<ApiResult<MyTableCallsDto>> mine([TableCode? code]) => venue.guest
      .call(getMyTableCalls, MyTableCallsRequest(code ?? table.code));
  Future<List<TableCallDto>> open() async =>
      (await venue.waiter.call(getOpenTableCalls, _none)).valueOrNull!.calls;
  Future<ApiResult<void>> finish(String id) =>
      venue.waiter.call(finishTableCall, FinishTableCallRequest(id));
  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);
  Future<Object?> query(String sql) async {
    final pool = openDatabase(venue.databaseUrl);
    try {
      return (await pool.execute(sql)).single.first;
    } finally {
      await pool.close();
    }
  }

  test('a guest calls, and staff see it until it is done', () async {
    expect((await mine()).valueOrNull, MyTableCallsDto(const []));
    expect((await call(.bill)).isOk, isTrue);
    expect((await call(.waiter)).isOk, isTrue);
    expect((await mine()).valueOrNull, MyTableCallsDto(TableCallKind.values));
    final [first, second] = await open();
    expect(first.table, const GuestTableDto(name: '12', zone: 'Terrace'));
    expect(
      (first.kind, second.kind),
      (TableCallKind.bill, TableCallKind.waiter),
    );
    expect(second.calledAt.isBefore(first.calledAt), isFalse);

    expect((await finish(first.id)).isOk, isTrue);
    expect(await open(), [second]);
    expect((await mine()).valueOrNull, MyTableCallsDto(const [.waiter]));
    expect(
      await query(
        'SELECT email FROM table_calls JOIN accounts a ON a.id = finished_by',
      ),
      'ana@example.com',
    );
    // Now it is a new call.
    expect((await call(.bill)).isOk, isTrue);
    expect((await open()).map((call) => call.kind), [
      TableCallKind.waiter,
      TableCallKind.bill,
    ]);
  });

  test('calling twice, or from two phones at once, is one call', () async {
    final results = await Future.wait([
      for (var i = 0; i < 8; i++) call(.waiter),
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    final before = await open();
    expect(before, hasLength(1));
    expect((await call(.waiter)).isOk, isTrue);
    expect(await open(), before);
    expect(await query('SELECT count(*) FROM table_calls'), 1);
  });

  test('two waiters at once can both finish it', () async {
    await call(.waiter);
    final id = (await open()).single.id;
    final results = await Future.wait([for (var i = 0; i < 4; i++) finish(id)]);
    expect(results.every((result) => result.isOk), isTrue);
    expect(await open(), isEmpty);
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await finish(id), .notFound);
    }
  });

  test('an old or unknown code calls nobody', () async {
    final old = table.code;
    await venue.boss.call(renewTableCode, TableIdRequest(table.id));
    for (final code in [old, TableCode.random()]) {
      expectCode(await call(.waiter, code: code), .notFound);
      expectCode(await mine(code), .notFound);
    }
    expect(await open(), isEmpty);
  });

  test('a full pub can call at once from one address', () async {
    // Every one of them has another code. That these are of no table is enough
    // to see that the address is not refused.
    for (var tens = 0; tens < 30; tens++) {
      final results = await Future.wait([
        for (var i = 0; i < 10; i++) call(.waiter, code: .random()),
      ]);
      for (final result in results) {
        expectCode(result, .notFound);
      }
    }
  });

  test('one table can only call so often, and others still can', () async {
    final other = await addTable('13');
    final results = [for (var i = 0; i < 11; i++) await call(.waiter)];
    expect(results.take(10).every((result) => result.isOk), isTrue);
    expectCode(results.last, .rateLimited);
    expect((await call(.waiter, code: other.code)).isOk, isTrue);
    expect(await open(), hasLength(2));
  });

  test('guests do not see or finish the calls of others', () async {
    await call(.waiter);
    final before = await open();
    expectCode(await venue.guest.call(getOpenTableCalls, _none), .unauthorized);
    expectCode(
      await venue.guest.call(
        finishTableCall,
        FinishTableCallRequest(before.single.id),
      ),
      .unauthorized,
    );
    expect(await open(), before);
  });

  test('guests cannot call while ordering is off', () async {
    final code = table.code;
    venue = await openVenue(postgres, onlineOrdering: false);
    expectCode(await call(.waiter, code: code), .notFound);
    expectCode(await mine(code), .notFound);
    expect(await open(), isEmpty); // The board still works.
  });

  test('a table is renamed and deleted together with its calls', () async {
    await call(.waiter);
    await venue.boss.call(
      saveTable,
      SaveTableRequest(id: table.id, name: '14', zone: null),
    );
    final renamed = (await open()).single;
    expect(renamed.table, const GuestTableDto(name: '14', zone: null));
    final deleted = await venue.boss.call(
      deleteTable,
      TableIdRequest(table.id),
    );
    expect(deleted.isOk, isTrue);
    expect(await open(), isEmpty);
    expectCode(await finish(renamed.id), .notFound);
  });

  test('looking does not keep a session alive, but finishing does', () async {
    const lastUse =
        'SELECT last_used_at FROM sessions s JOIN accounts a ON a.id = '
        "s.account_id WHERE a.email = 'ana@example.com'";
    await call(.waiter);
    final before = await query(lastUse);
    final id = (await open()).single.id;
    expect(await query(lastUse), before);
    await finish(id);
    expect(await query(lastUse), isNot(before));
  });

  test('tells the staff at once, but only when something changed', () async {
    final socket = await venue.waiter.listen();
    final events = StreamIterator(
      socket.map(
        (text) => LiveEvent.fromJson(
          jsonDecode(text as String) as Map<String, Object?>,
        ).type,
      ),
    );
    final heard = <String>[];
    Future<void> next() async {
      expect(await events.moveNext(), isTrue);
      heard.add(events.current);
    }

    await next();
    await call(.waiter);
    await next();
    final id = (await open()).single.id;
    await call(.waiter); // Still the same call.
    await call(.waiter, code: .random());
    await finish(id);
    await finish(id);
    await next();
    final by = (await venue.database.staff.list()).members.first.accountId;
    await venue.database.tables.save(
      SaveTableRequest(id: table.id, name: 'Terrace', zone: null),
      by: by,
    );
    await next();
    await venue.database.tables.savePlan(
      SavePlanRequest({table.id: const TableSpot(x: 0, y: 0)}),
      by: by,
    );
    await next();
    await venue.database.tables.save(
      const SaveTableRequest(id: null, name: 'New', zone: null),
      by: by,
    );
    await next();
    await venue.database.tables.delete(table.id, by: by);
    await next();
    // Whatever was said too much would come before this.
    venue.database.live.publish('end');
    await next();
    expect(heard, [
      LiveEvent.heartbeat,
      for (var i = 0; i < 2; i++) tableCallsChangedEvent,
      for (var i = 0; i < 4; i++) tablesChangedEvent,
      'end',
    ]);
    await socket.close();
  });

  test('adding the calls keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0009') < 0) {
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
    await before.close();
    final pool = openDatabase(url);
    addTearDown(pool.close);
    await pool.execute(
      "INSERT INTO venue_tables (name, code) VALUES ('12', 'AbCdEfGhIjKl')",
    );

    final after = await open(Directory('migrations'));
    addTearDown(after.close);
    final kept = (await after.tables.list()).tables.single;
    expect((kept.name, kept.code.value), ('12', 'AbCdEfGhIjKl'));
    expect((await after.calls.open()).calls, isEmpty);
    final called = await after.calls.call(
      CallStaffRequest(tableCode: kept.code, kind: .waiter),
    );
    expect(called.isOk, isTrue);
  });

  test('the database refuses bad rows', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    for (final values in [
      "'taxi', now(), NULL, NULL",
      "'bill', now(), now() - interval '1 second', NULL",
      "'bill', now(), NULL, (SELECT id FROM accounts LIMIT 1)",
    ]) {
      await expectLater(
        pool.execute(
          'INSERT INTO table_calls '
          '(table_id, kind, called_at, finished_at, finished_by) '
          "SELECT '${table.id}', $values",
        ),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '23514')),
        reason: values,
      );
    }
  });
}

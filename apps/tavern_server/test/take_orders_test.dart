import 'dart:io';

import 'package:postgres/postgres.dart' show ResultRow;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

typedef _Refusal = (TakeOrderRequest, ApiErrorCode, Map<String, String>);

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late TableDto table;
  late MenuItemDto drink;
  late MenuItemDto other;
  Future<void> open({bool onlineOrdering = true}) async {
    venue = await openVenue(
      postgres,
      onlineOrdering: onlineOrdering,
      venueCode: true,
    );
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: 'Terrace'),
    );
    table = (await venue.boss.call(
      getTables,
      _none,
    )).valueOrNull!.tables.single;
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    [drink, other, ...] = [
      for (final category in menu.categories)
        for (final item in category.items)
          if (item.isAvailable) item,
    ];
  }

  TakeOrderRequest request({
    Map<String, int>? items,
    int? total,
    OrderToken? token,
    String? tableId,
    String? pickupName,
    String? note,
  }) => TakeOrderRequest(
    tableId: pickupName == null ? tableId ?? table.id : null,
    pickupName: pickupName,
    token: token ?? .random(),
    items: [
      for (final MapEntry(:key, :value) in (items ?? {drink.id: 2}).entries)
        OrderItemRequest(itemId: key, quantity: value),
    ],
    note: note,
    expectedTotal: _eur(total ?? 2 * drink.price.minorUnits),
  );
  Future<ApiResult<OrderDto>> take(TakeOrderRequest body) =>
      venue.waiter.call(takeOrder, body);
  Future<List<OrderDto>> board() async =>
      (await venue.waiter.call(getOpenOrders, _none)).valueOrNull!.orders;
  Future<List<ResultRow>> sql(String statement) async {
    final pool = openDatabase(venue.databaseUrl);
    try {
      return await pool.execute(statement);
    } finally {
      await pool.close();
    }
  }

  test('an order that staff take goes everywhere like any other', () async {
    // The rules for guests' own phones are not for staff.
    await open(onlineOrdering: false);
    final body = request(
      items: {other.id: 1, drink.id: 2},
      total: other.price.minorUnits + 2 * drink.price.minorUnits,
      note: ' No\nice ',
    );
    final result = await take(body);
    expect(result.errorOrNull, isNull);
    final order = result.valueOrNull!;
    expect(order.table, const GuestTableDto(name: '12', zone: 'Terrace'));
    expect(order.status, OrderStatus.placed);
    expect(order.takenBy, 'Ana');
    expect(order.note, 'No ice');
    expect(order.total, body.expectedTotal);
    expect(order.lines, [
      OrderLineDto(
        name: other.name,
        quantity: 1,
        unitPrice: other.price,
        position: 0,
      ),
      OrderLineDto(
        name: drink.name,
        quantity: 2,
        unitPrice: drink.price,
        position: 1,
      ),
    ]);
    expect(await board(), [order]);
    final bills = (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    expect(bills.bills.single.orders, [order]);
    expect(bills.bills.single.total, order.total);
    final tickets = await venue.waiter.call(getOpenTickets, _none);
    expect([
      for (final ticket in tickets.valueOrNull!.tickets)
        for (final line in ticket.lines) line.name,
    ], unorderedEquals([other.name, drink.name]));
  });

  test('staff order for people without a table, by name', () async {
    // Guests cannot do so here, and many already wait.
    await open(onlineOrdering: false);
    await sql('''
WITH b AS (
  INSERT INTO bills (is_takeaway, currency_code)
  SELECT true, 'EUR' FROM generate_series(1, ${OrderRepository.maxWaitingTakeaway})
  RETURNING id
)
INSERT INTO orders (bill_id, table_name, token_hash)
SELECT id, 'Max', sha256(id::text::bytea) FROM b''');
    final body = request(pickupName: 'Eva');
    final first = (await take(body)).valueOrNull!;
    expect(
      first.table,
      const GuestTableDto(name: 'Eva', zone: null, isTakeaway: true),
    );
    expect(first.takenBy, 'Ana');
    expect((await take(body)).valueOrNull, first); // It is there already.
    // Somebody else with that name has a bill of their own.
    final second = (await take(request(pickupName: 'Eva'))).valueOrNull!;
    final bills = (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    expect([
      for (final bill in bills.bills)
        if (bill.table.table.name == 'Eva') bill.orders.single.id,
    ], unorderedEquals([first.id, second.id]));
    expect(
      (await take(request(pickupName: 'Eva', total: 1))).errorOrNull!.code,
      ApiErrorCode.conflict,
    );
    final guest = await venue.guest.call(takeOrder, request(pickupName: 'Eva'));
    expect(guest.errorOrNull!.code, ApiErrorCode.unauthorized);
  });

  test('guests and staff order at once, and it is one bill', () async {
    await open();
    await venue.boss.call(renewVenueCode, _none);
    final code = (await venue.waiter.call(
      getVenueCode,
      _none,
    )).valueOrNull!.code;
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) ...[
        take(request()),
        venue.guest.call(
          placeOrder,
          PlaceOrderRequest(
            tableCode: table.code,
            venueCode: code,
            token: .random(),
            items: request().items,
            note: null,
            expectedTotal: request().expectedTotal,
          ),
        ),
      ],
    ]);
    expect(results.map((result) => result.errorOrNull), everyElement(isNull));
    expect(results.map((result) => result.valueOrNull!.takenBy), [
      for (var i = 0; i < 4; i++) ...['Ana', null],
    ]);
    final bills = (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    expect(bills.bills.single.total, _eur(16 * drink.price.minorUnits));
  });

  test('sending it again does not order twice', () async {
    await open();
    final body = request();
    final results = await Future.wait([for (var i = 0; i < 5; i++) take(body)]);
    final first = results.first.valueOrNull!;
    expect(results.map((r) => r.valueOrNull), everyElement(first));
    // Also if it is sold out and has another price by now.
    await sql(
      'UPDATE menu_items SET is_available = false, '
      'price_minor_units = price_minor_units + 1',
    );
    expect((await take(body)).valueOrNull, first);
    // Also if the table is gone. Its bill has to be closed for that.
    await sql('UPDATE bills SET closed_at = now()');
    final gone = await venue.boss.call(deleteTable, TableIdRequest(table.id));
    expect(gone.isOk, isTrue);
    expect((await take(body)).valueOrNull, first);
    expect(await board(), [first]);
  });

  test('refuses what cannot be ordered, and stores nothing', () async {
    await open();
    await venue.waiter.call(
      setMenuItemAvailability,
      SetAvailabilityRequest(other.id, isAvailable: false),
    );
    final price = drink.price.minorUnits;
    for (final (body, code, errors) in <_Refusal>[
      (
        request(items: {other.id: 1}, total: other.price.minorUnits),
        .conflict,
        {'items': 'unavailable'},
      ),
      (
        request(items: {drink.id: 2, 'nope': 1}),
        .conflict,
        {'items': 'unavailable'},
      ),
      (request(total: 2 * price - 1), .conflict, {'items': 'price'}),
      (request(total: 2 * price + 1), .conflict, {'items': 'price'}),
      (
        request(tableId: '00000000-0000-0000-0000-000000000000'),
        .notFound,
        const {},
      ),
      (request(tableId: 'x\u0000'), .notFound, const {}),
      (request(tableId: table.code.value), .notFound, const {}),
      (request(note: 'x' * 301), .validationFailed, {'note': 'invalid'}),
    ]) {
      final error = (await take(body)).errorOrNull!;
      expect(error.code, code);
      expect(error.fieldErrors, errors);
    }
    final guest = await venue.guest.call(takeOrder, request());
    expect(guest.errorOrNull!.code, ApiErrorCode.unauthorized);
    expect((await sql('SELECT count(*) FROM orders')).single.single, 0);
    expect((await sql('SELECT count(*) FROM bills')).single.single, 0);
  });

  test('an order stays when the account of who took it goes', () async {
    await open();
    final order = (await take(request())).valueOrNull!;
    // Whoever set the venue up has no name.
    await sql('DELETE FROM staff_profiles');
    expect((await board()).single.takenBy, 'ana@example.com');
    await sql("DELETE FROM accounts WHERE email = 'ana@example.com'");
    final orders = await venue.boss.call(getOpenOrders, _none);
    final now = orders.valueOrNull!.orders.single;
    expect((now.id, now.total, now.takenBy), (order.id, order.total, null));
  });

  test('orders from before are from guests', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0038') < 0) {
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
    // Like the server from before, which can still run for a moment.
    Future<void> add(String hash) => pool.execute('''
WITH bill AS (
  INSERT INTO bills (currency_code, is_takeaway) VALUES ('EUR', true)
  RETURNING id
), added AS (
  INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, 'Eva', decode(repeat('$hash', 32), 'hex') FROM bill RETURNING id
)
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
SELECT id, 0, 'lager', '{"en": "Lager"}', 1, 380 FROM added''');
    await add('01');
    final after = await migrated(Directory('migrations'));
    addTearDown(after.close);
    await add('02');
    final orders = (await after.orders.open()).orders;
    expect(
      [for (final order in orders) (order.table.name, order.takenBy)],
      [('Eva', null), ('Eva', null)],
    );
  });
}

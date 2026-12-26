import 'dart:async';
import 'dart:convert';
import 'dart:io' show WebSocketException;

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late TableDto table;
  late MenuItemDto drink;
  late MenuItemDto other;
  Future<List<TableDto>> tables() async =>
      (await venue.boss.call(getTables, _none)).valueOrNull!.tables;
  setUp(() async {
    venue = await openVenue(postgres);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: 'Terrace'),
    );
    table = (await tables()).single;
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    [drink, other, ...] = [
      for (final category in menu.categories)
        for (final item in category.items)
          if (item.isAvailable) item,
    ];
  });

  PlaceOrderRequest request({
    Map<String, int>? items,
    int? total,
    OrderToken? token,
    TableCode? code,
    String? note,
  }) => PlaceOrderRequest(
    tableCode: code ?? table.code,
    token: token ?? .random(),
    items: [
      for (final MapEntry(:key, :value) in (items ?? {drink.id: 2}).entries)
        OrderItemRequest(itemId: key, quantity: value),
    ],
    note: note,
    expectedTotal: _eur(total ?? 2 * drink.price.minorUnits),
  );
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest body) =>
      venue.guest.call(placeOrder, body);
  Future<List<OrderDto>> open() async =>
      (await venue.waiter.call(getOpenOrders, _none)).valueOrNull!.orders;
  Future<List<OrderDto>> mine(List<OrderToken> tokens) async =>
      (await venue.guest.call(
        getMyOrders,
        MyOrdersRequest(tokens),
      )).valueOrNull!.orders;
  Future<ApiResult<void>> move(String id, OrderStatus status) => venue.waiter
      .call(setOrderStatus, SetOrderStatusRequest(id, status: status));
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

  test('a guest orders, and staff and the guest see the same', () async {
    final body = request(
      items: {other.id: 1, drink.id: 2},
      total: other.price.minorUnits + 2 * drink.price.minorUnits,
      note: ' No\nice ',
    );
    final order = (await place(body)).valueOrNull!;
    expect(order.table, const GuestTableDto(name: '12', zone: 'Terrace'));
    expect(order.status, OrderStatus.placed);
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
    expect(await open(), [order]);
    expect(await mine([body.token, .random()]), [order]);
    expect(await mine([.random()]), isEmpty);
    expect(await mine([]), isEmpty);
  });

  test('sending an order again does not order twice', () async {
    final body = request();
    final results = await Future.wait([
      for (var i = 0; i < 5; i++) place(body),
    ]);
    final first = results.first.valueOrNull!;
    expect(results.map((r) => r.valueOrNull), everyElement(first));
    // Also if the menu and the code of the table have changed since.
    await venue.boss.call(deleteMenuItem, MenuEntryIdRequest(drink.id));
    await venue.boss.call(renewTableCode, TableIdRequest(table.id));
    expect((await place(body)).valueOrNull, first);
    expect(await open(), [first]);
  });

  test('the same order for two tables at once is one order', () async {
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '13', zone: null),
    );
    final token = OrderToken.random();
    final results = await Future.wait([
      for (final table in await tables())
        for (var i = 0; i < 3; i++)
          place(request(token: token, code: table.code)),
    ]);
    final first = results.first.valueOrNull!;
    expect(results.map((r) => r.valueOrNull), everyElement(first));
    expect(await open(), [first]);
  });

  test('a renamed table has its new name on the next order', () async {
    final before = (await place(request())).valueOrNull!;
    await venue.boss.call(
      saveTable,
      SaveTableRequest(id: table.id, name: '14', zone: null),
    );
    final after = (await place(request())).valueOrNull!;
    expect(before.table.name, '12');
    expect(after.table, const GuestTableDto(name: '14', zone: null));
    expect(await open(), [before, after]);
    expect(await query('SELECT count(*) FROM bills'), 1);
  });

  test('guests cannot order while ordering is off', () async {
    final closed = await openVenue(postgres, onlineOrdering: false);
    final menu = await closed.guest.call(getMenu, _none);
    expect(menu.isOk, isTrue);
    final pool = openDatabase(closed.databaseUrl);
    addTearDown(pool.close);
    final refused = await closed.guest.call(placeOrder, request());
    expectCode(refused, .forbidden);
    expect(refused.errorOrNull!.fieldErrors, {'ordering': 'off'});
    final orders = await pool.execute('SELECT 1 FROM orders');
    expect(orders, isEmpty);
  });

  test('orders at once share one open bill', () async {
    final results = await Future.wait([
      for (var i = 0; i < 10; i++) place(request()),
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    expect(await query('SELECT count(*) FROM bills'), 1);
    expect((await open()).map((order) => order.number).toSet(), hasLength(10));
  });

  test('refuses what is not on the menu like that', () async {
    await venue.waiter.call(
      setMenuItemAvailability,
      SetAvailabilityRequest(other.id, isAvailable: false),
    );
    final price = drink.price.minorUnits;
    for (final (body, field) in [
      (request(items: {other.id: 1}), 'unavailable'),
      (request(items: {drink.id: 2, 'nope': 1}), 'unavailable'),
      (request(items: {'\u0000': 1}), 'unavailable'),
      (request(total: 2 * price - 1), 'price'),
      (request(total: 0), 'price'),
      (request(total: 2 * price + 1), 'price'),
    ]) {
      final result = await place(body);
      expectCode(result, .conflict);
      expect(result.errorOrNull!.fieldErrors, {'items': field});
      expect(await mine([body.token]), isEmpty);
    }
    final inYen = await place(
      PlaceOrderRequest(
        tableCode: table.code,
        token: .random(),
        items: request().items,
        note: null,
        expectedTotal: Money(minorUnits: 2 * price, currencyCode: 'JPY'),
      ),
    );
    expect(inYen.errorOrNull!.fieldErrors, {'items': 'price'});
    expectCode(await place(request(code: .random())), .notFound);
    expectCode(await place(request(note: 'x' * 301)), .validationFailed);
    expect(await query('SELECT count(*) FROM bills'), 0);
  });

  test('a new price does not change an old order', () async {
    final body = request();
    final before = (await place(body)).valueOrNull!;
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    final category = menu.categories.firstWhere((c) => c.items.contains(drink));
    final saved = await venue.boss.call(
      saveMenuItem,
      SaveMenuItemRequest(
        id: drink.id,
        categoryId: category.id,
        name: LocalizedText(const {'en': 'Other name'}),
        description: null,
        price: _eur(drink.price.minorUnits + 50),
        allergens: const {},
      ),
    );
    expect(saved.isOk, isTrue);
    expect(await mine([body.token]), [before]);
    expectCode(await place(request()), .conflict);
  });

  test('staff move an order on, and it leaves the board', () async {
    final body = request();
    final order = (await place(body)).valueOrNull!;
    expect((await move(order.id, .accepted)).isOk, isTrue);
    expectCode(await move(order.id, .accepted), .conflict);
    expect((await open()).single.status, OrderStatus.accepted);
    expect((await move(order.id, .served)).isOk, isTrue);
    expectCode(await move(order.id, .cancelled), .conflict);
    expect(await open(), isEmpty);
    expect((await mine([body.token])).single.status, OrderStatus.served);
    expect(
      await query(
        "SELECT string_agg(status || ' ' || email, ', ' ORDER BY c.id) "
        'FROM order_status_changes c JOIN accounts a ON a.id = account_id',
      ),
      'accepted ana@example.com, served ana@example.com',
    );
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await move(id, .ready), .notFound);
    }
  });

  test('two waiters at once: one of them moves it', () async {
    final order = (await place(request())).valueOrNull!;
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) move(order.id, .accepted),
    ]);
    expect(results.where((result) => result.isOk), hasLength(1));
  });

  test('guests do not see or move the orders of others', () async {
    final order = (await place(request())).valueOrNull!;
    expectCode(await venue.guest.call(getOpenOrders, _none), .unauthorized);
    expectCode(
      await venue.guest.call(
        setOrderStatus,
        SetOrderStatusRequest(order.id, status: .served),
      ),
      .unauthorized,
    );
  });

  test('a table with an open bill cannot be deleted', () async {
    final body = request();
    await place(body);
    Future<ApiResult<void>> delete() =>
        venue.boss.call(deleteTable, TableIdRequest(table.id));
    final refused = await delete();
    expectCode(refused, .conflict);
    expect(refused.errorOrNull!.fieldErrors, {'bill': 'open'});
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await pool.execute('UPDATE bills SET closed_at = now()');
    expect((await delete()).isOk, isTrue);
    expect((await mine([body.token])).single.table.name, '12');
  });

  test('a full pub can order at once from one address', () async {
    // Every one of them has another code. That these are of no table is enough
    // to see that the address is not refused.
    for (var tens = 0; tens < 30; tens++) {
      final results = await Future.wait([
        for (var i = 0; i < 10; i++) place(request(code: .random())),
      ]);
      for (final result in results) {
        expectCode(result, .notFound);
      }
    }
  });

  test('one table can only send so many orders in a minute', () async {
    final results = [for (var i = 0; i < 21; i++) await place(request())];
    expect(results.take(20).every((result) => result.isOk), isTrue);
    expectCode(results.last, .rateLimited);
  });

  test('the token is not in the database', () async {
    final body = request();
    await place(body);
    expect(
      await query("SELECT encode(token_hash, 'escape') FROM orders"),
      isNot(contains(body.token.value)),
    );
  });

  test('a board that nobody touches does not keep a session alive', () async {
    const lastUse =
        'SELECT last_used_at FROM sessions s JOIN accounts a ON a.id = '
        "s.account_id WHERE a.email = 'ana@example.com'";
    final order = (await place(request())).valueOrNull!;
    final before = await query(lastUse);
    await open();
    await (await venue.waiter.listen()).close();
    expect(await query(lastUse), before);
    await move(order.id, .accepted);
    expect(await query(lastUse), isNot(before));
  });

  test('tells the staff at once when orders change', () async {
    await expectLater(venue.guest.listen(), throwsA(isA<WebSocketException>()));
    await expectLater(
      venue.waiter.listen(site: 'cross-site'),
      throwsA(isA<WebSocketException>()),
    );
    final socket = await venue.waiter.listen();
    final events = StreamIterator(
      socket.map(
        (text) => LiveEvent.fromJson(
          jsonDecode(text as String) as Map<String, Object?>,
        ).type,
      ),
    );
    Future<String> next() async {
      expect(await events.moveNext(), isTrue);
      return events.current;
    }

    expect(await next(), LiveEvent.heartbeat);
    final order = (await place(request())).valueOrNull!;
    expect(await next(), ordersChangedEvent);
    expect(await open(), [order]); // It is stored by the time staff hear.

    expectCode(await place(request(total: 1)), .conflict); // Nothing changed.
    expect((await move(order.id, .ready)).isOk, isTrue);
    expect(await next(), ordersChangedEvent);
    expect((await open()).single.status, OrderStatus.ready);
    await socket.close();
  });
}

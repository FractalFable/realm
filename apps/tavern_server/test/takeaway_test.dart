import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();
const _eva = GuestTableDto(name: 'Eva', zone: null, isTakeaway: true);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late Pool<void> pool;
  late MenuItemDto item;
  setUp(() async {
    venue = await openVenue(postgres);
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    item = menu.categories
        .expand((category) => category.items)
        .firstWhere((item) => item.isAvailable && item.price.minorUnits > 1);
  });

  PlaceOrderRequest request({String name = 'Eva', OrderToken? token}) =>
      PlaceOrderRequest(
        pickupName: name,
        token: token ?? .random(),
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price,
      );
  Future<ApiResult<OrderDto>> place(PlaceOrderRequest body) =>
      venue.guest.call(placeOrder, body);
  void expectConflict(ApiResult<void> result, Map<String, String> fields) {
    expect(result.errorOrNull?.code, ApiErrorCode.conflict);
    expect(result.errorOrNull?.fieldErrors, fields);
  }

  test('a guest orders without a table, and staff see who it is for', () async {
    final body = request();
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) place(body), // Sent again is one order.
    ]);
    final order = results.first.valueOrNull!;
    expect(results.map((r) => r.valueOrNull), everyElement(order));
    expect(order.table, _eva);

    final board = await venue.waiter.call(getOpenOrders, _none);
    expect(board.valueOrNull!.orders, [order]);
    final mine = await venue.guest.call(
      getMyOrders,
      MyOrdersRequest([body.token]),
    );
    expect(mine.valueOrNull!.orders, [order]);
    final tickets = await venue.waiter.call(getOpenTickets, _none);
    expect(tickets.valueOrNull!.tickets.single.table, _eva);
  });

  test('every order has a bill of its own', () async {
    await place(request());
    // Half of an emoji, which only a broken app would send.
    final half = await place(
      request(name: 'Max${String.fromCharCode(0xd800)}'),
    );
    expect(half.isOk, isTrue);
    final open = (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    expect(open.bills, hasLength(2));
    expect(open.bills.first.table.table, _eva);
    expect(open.bills.first.due, item.price);
  });

  test('only so many can wait for staff', () async {
    final body = request();
    final order = (await place(body)).valueOrNull!;
    await pool.execute('''
WITH b AS (
  INSERT INTO bills (is_takeaway, currency_code)
  SELECT true, 'EUR' FROM generate_series(3, ${OrderRepository.maxWaitingTakeaway})
  RETURNING id
)
INSERT INTO orders (bill_id, table_name, token_hash)
SELECT id, 'Max', sha256(id::text::bytea) FROM b''');
    final results = await Future.wait([
      for (var i = 0; i < 3; i++) place(request()),
    ]);
    expect(results.where((result) => result.isOk), hasLength(1));
    for (final result in results.where((result) => !result.isOk)) {
      expectConflict(result, {'takeaway': 'busy'});
    }
    expect((await place(body)).valueOrNull, order); // It is there already.

    await venue.waiter.call(
      setOrderStatus,
      SetOrderStatusRequest(order.id, status: .accepted),
    );
    expect((await place(request())).isOk, isTrue);
    expectConflict(await place(request()), {'takeaway': 'busy'});
    // What staff take themselves leaves guests their room.
    await pool.execute(
      'UPDATE orders SET taken_by = (SELECT id FROM accounts LIMIT 1) '
      "WHERE table_name = 'Max'",
    );
    expect((await place(request())).isOk, isTrue);
  });

  test('the menu and the stock count as for a table', () async {
    final stock = await venue.boss.call(
      saveStockItem,
      SaveStockItemRequest(
        id: null,
        name: 'Bottle',
        containerMl: null,
        lowAt: 1,
        uses: [StockUseDto(itemId: item.id, amount: 1)],
      ),
    );
    expect(stock.isOk, isTrue);
    final listed = await venue.waiter.call(getStock, _none);
    final counted = await venue.waiter.call(
      countStock,
      CountStockRequest(
        listed.valueOrNull!.items.single.id,
        const StockLevel(inStock: 10),
      ),
    );
    expect(counted.isOk, isTrue);
    Future<int> level() async => (await venue.waiter.call(
      getStock,
      _none,
    )).valueOrNull!.items.single.level.inStock;
    final before = await level();
    final cheap = PlaceOrderRequest(
      pickupName: 'Eva',
      token: .random(),
      items: [OrderItemRequest(itemId: item.id, quantity: 1)],
      note: null,
      expectedTotal: Money(minorUnits: 1, currencyCode: 'EUR'),
    );
    expectConflict(await place(cheap), {'items': 'price'});
    expect(await level(), before);
    expect((await place(request())).isOk, isTrue);
    expect(await level(), before - 1);

    await venue.boss.call(
      setMenuItemAvailability,
      SetAvailabilityRequest(item.id, isAvailable: false),
    );
    expectConflict(await place(request()), {'items': 'unavailable'});
  });

  test('one address cannot send many', () async {
    final body = request();
    for (var i = 0; i < 10; i++) {
      expect((await place(body)).isOk, isTrue);
    }
    final result = await place(body);
    expect(result.errorOrNull?.code, ApiErrorCode.rateLimited);
  });

  group('takes no new orders', () {
    // Summer time, so the venue's clock is an hour ahead of UTC.
    late DateTime now;
    late PlaceOrderRequest early;
    late OrderDto order;
    setUp(() async {
      now = DateTime.utc(2026, 6, 17, 20, 59); // A Wednesday.
      venue = await openVenue(postgres, clock: () => now);
      await venue.database.venue.replace(
        readVenueFile(File('example/example_venue.json')), // Open 10 to 22.
      );
      early = request();
      order = (await place(early)).valueOrNull!;
    });
    Future<TakeawayDto?> load() async =>
        (await venue.guest.call(getTakeaway, _none)).valueOrNull;
    Future<TakeawayDto?> pause({required bool isPaused}) async =>
        (await venue.waiter.call(
          pauseTakeaway,
          PauseTakeawayRequest(isPaused: isPaused),
        )).valueOrNull;

    test('while the venue is closed by its own clock', () async {
      const open = TakeawayDto(isVenueOpen: true, isPaused: false);
      expect(await load(), open);
      now = DateTime.utc(2026, 6, 17, 21);
      expect(
        await load(),
        const TakeawayDto(isVenueOpen: false, isPaused: false),
      );
      expectConflict(await place(request()), {'takeaway': 'closed'});
      expect((await place(early)).valueOrNull, order); // It is there already.

      now = DateTime.utc(2026, 12, 16, 21, 59); // Winter time.
      expect(await load(), open);
      expect((await place(request())).isOk, isTrue);
    });

    test('while staff have paused it', () async {
      final socket = await venue.boss.listen();
      final types = socket
          .map((text) => (jsonDecode(text as String) as Map)['type'])
          .where((type) => type != LiveEvent.heartbeat)
          .first;
      const paused = TakeawayDto(isVenueOpen: true, isPaused: true);
      expect(await pause(isPaused: true), paused);
      expect(await types, takeawayChangedEvent);
      await socket.close();
      expect(await pause(isPaused: true), paused); // A colleague was faster.
      expect(await load(), paused);
      expectConflict(await place(request()), {'takeaway': 'paused'});
      expect((await place(early)).valueOrNull, order);

      for (var i = 0; i < 2; i++) {
        expect((await pause(isPaused: false))?.canOrder, isTrue);
      }
      expect((await place(request())).isOk, isTrue);
    });

    test('but only staff can pause it', () async {
      final result = await venue.guest.call(
        pauseTakeaway,
        const PauseTakeawayRequest(isPaused: true),
      );
      expect(result.errorOrNull?.code, ApiErrorCode.unauthorized);
      expect((await load())?.canOrder, isTrue);
    });

    test('but guests at a table can still order', () async {
      await venue.boss.call(
        saveTable,
        const SaveTableRequest(id: null, name: '12', zone: null),
      );
      final tables = await venue.boss.call(getTables, _none);
      await pause(isPaused: true);
      final result = await place(
        PlaceOrderRequest(
          tableCode: tables.valueOrNull!.tables.single.code,
          token: .random(),
          items: [OrderItemRequest(itemId: item.id, quantity: 1)],
          note: null,
          expectedTotal: item.price,
        ),
      );
      expect(result.isOk, isTrue);
    });
  });

  test('is only there if the venue wants it', () async {
    final closed = await openVenue(postgres, takeaway: false);
    final result = await closed.guest.call(placeOrder, request());
    expect(result.errorOrNull?.code, ApiErrorCode.forbidden);
    final orders = await closed.waiter.call(getOpenOrders, _none);
    expect(orders.valueOrNull!.orders, isEmpty);
    expect((await closed.boss.download(getTakeaway.path)).status, 404);
  });
}

import 'dart:io';

import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

/// What the test's menu has, at these prices.
const _prices = {'beer': 380, 'soup': 500, 'water': 0};

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late Pool<void> pool;
  late TableDto table;
  setUp(() async {
    venue = await openVenue(postgres);
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '1', zone: null),
    );
    table = (await venue.boss.call(
      getTables,
      _none,
    )).valueOrNull!.tables.single;
    for (final (position, MapEntry(:key, :value)) in _prices.entries.indexed) {
      await pool.execute(
        Sql.named('''
INSERT INTO menu_items (id, category_id, position, name, price_minor_units,
  currency_code, allergens)
SELECT @id::text, id, 1000 + @position::int4, jsonb_build_object('en', @id::text),
  @price::int8, 'EUR', '{}'
FROM menu_categories WHERE station = @station::text'''),
        parameters: {
          'id': key,
          'position': position,
          'price': value,
          'station': key == 'soup' ? 'kitchen' : 'bar',
        },
      );
    }
  });

  Future<OrderDto> order(Map<String, int> items, {OrderToken? token}) async =>
      (await venue.guest.call(
        placeOrder,
        PlaceOrderRequest(
          tableCode: table.code,
          token: token ?? .random(),
          items: [
            for (final MapEntry(:key, :value) in items.entries)
              OrderItemRequest(itemId: key, quantity: value),
          ],
          note: null,
          expectedTotal: _eur(
            items.entries.fold(0, (sum, e) => sum + _prices[e.key]! * e.value),
          ),
        ),
      )).valueOrNull!;

  /// Removes [quantity] of the line at [position], of which there were [seen].
  Future<ApiResult<void>> remove(
    OrderDto order,
    int position,
    int quantity, {
    required int seen,
    Browser? by,
  }) => (by ?? venue.waiter).call(
    removeOrderItem,
    RemoveOrderItemRequest(
      orderId: order.id,
      position: position,
      quantity: quantity,
      seen: seen,
    ),
  );

  Future<List<BillDto>> bills() async =>
      (await venue.waiter.call(getOpenBills, _none)).valueOrNull!.bills;
  Future<ApiResult<void>> pay(int amount) async => await venue.waiter.call(
    recordPayment,
    RecordPaymentRequest(
      key: .random(),
      billId: (await bills()).single.id,
      method: .cash,
      amount: _eur(amount),
    ),
  );
  Future<OrderDto> mine(OrderToken token) async => (await venue.guest.call(
    getMyOrders,
    MyOrdersRequest([token]),
  )).valueOrNull!.orders.single;
  Future<ApiResult<void>> move(OrderDto order, OrderStatus status) => venue
      .waiter
      .call(setOrderStatus, SetOrderStatusRequest(order.id, status: status));
  void expectRefused(ApiResult<void> result, Map<String, String> fields) {
    expect(result.errorOrNull?.code, ApiErrorCode.conflict);
    expect(result.errorOrNull?.fieldErrors, fields);
  }

  Future<Object?> query(String sql) async =>
      (await pool.execute(sql)).single.first;

  test('what staff remove is gone for everybody', () async {
    final token = OrderToken.random();
    final placed = await order({'beer': 3, 'soup': 1}, token: token);
    expect(placed.lines.map((line) => line.position), [0, 1]);
    expect(placed.removed, isEmpty);

    expect((await remove(placed, 0, 1, seen: 3)).isOk, isTrue);
    expect((await remove(placed, 0, 1, seen: 2)).isOk, isTrue);
    expect((await remove(placed, 1, 1, seen: 1)).isOk, isTrue);
    final now = await mine(token);
    expect(now.status, OrderStatus.placed);
    expect(now.total, _eur(380));
    expect(now.lines.single.quantity, 1);
    expect(now.removed, [
      OrderLineDto(
        name: LocalizedText({'en': 'beer'}),
        quantity: 2,
        unitPrice: _eur(380),
      ),
      OrderLineDto(
        name: LocalizedText({'en': 'soup'}),
        quantity: 1,
        unitPrice: _eur(500),
      ),
    ]);
    final board = await venue.waiter.call(getOpenOrders, _none);
    expect(board.valueOrNull!.orders, [now]);
    final bill = (await bills()).single;
    expect(bill.orders, [now]);
    expect((bill.total, bill.due), (_eur(380), _eur(380)));

    final tickets = await venue.waiter.call(getOpenTickets, _none);
    final ticket = tickets.valueOrNull!.tickets.single;
    expect(
      (ticket.station, ticket.lines.single.quantity),
      (PrepStation.bar, 1),
    );

    final today = DateTime.now().toUtc();
    final sales = (await venue.boss.call(
      getSalesStatistics,
      SalesStatisticsRequest([
        today.subtract(const Duration(hours: 12)),
        today.add(const Duration(hours: 12)),
      ]),
    )).valueOrNull!.currencies.single;
    expect(sales.items.map((item) => (item.itemId, item.quantity)), [
      ('beer', 1),
    ]);
    expect(sales.days.single.amount, 380);

    expect(
      await query('''
SELECT string_agg(concat_ws(' ', position, seen, quantity, item_id, email), ', '
  ORDER BY position, seen DESC)
FROM order_removals JOIN accounts a ON a.id = account_id'''),
      '0 3 1 beer ana@example.com, 0 2 1 beer ana@example.com, '
      '1 1 1 soup ana@example.com',
    );
  });

  test('sending a removal again removes nothing more', () async {
    final placed = await order({'beer': 3});
    final results = await Future.wait([
      for (var i = 0; i < 5; i++) remove(placed, 0, 1, seen: 3),
    ]);
    expect(results.map((result) => result.isOk), everyElement(isTrue));
    expect((await bills()).single.total, _eur(760));
    // Also if somebody has removed more by then, and if the bill is closed.
    await remove(placed, 0, 1, seen: 2, by: venue.boss);
    expect((await remove(placed, 0, 1, seen: 3)).isOk, isTrue);
    expect((await bills()).single.total, _eur(380));
    await pay(380);
    expect((await remove(placed, 0, 1, seen: 3)).isOk, isTrue);
    expect(await query('SELECT sum(quantity)::int4 FROM order_removals'), 2);
  });

  test('two people who correct the same mistake do it once', () async {
    final placed = await order({'beer': 3});
    final results = await Future.wait([
      remove(placed, 0, 1, seen: 3),
      remove(placed, 0, 1, seen: 3, by: venue.boss),
    ]);
    expect(results.where((result) => result.isOk), hasLength(1));
    expectRefused(results.singleWhere((result) => !result.isOk), {
      'items': 'changed',
    });
    // Nor does the same person change what they said.
    expectRefused(await remove(placed, 0, 2, seen: 3), {'items': 'changed'});
    expect((await bills()).single.total, _eur(760));
  });

  test('nothing goes that guests have paid for', () async {
    final placed = await order({'beer': 2, 'soup': 1});
    await pay(1000);
    expectRefused(await remove(placed, 0, 1, seen: 2), {'payments': 'paid'});
    await order({'beer': 1});
    expect((await remove(placed, 0, 1, seen: 2)).isOk, isTrue);
    expect((await bills()).single.due, _eur(260));
    await pay(260);
    expectRefused(await remove(placed, 0, 1, seen: 1), {'bill': 'closed'});
    expect(
      await query(
        'SELECT sum(quantity * unit_price_minor_units)::int8 FROM order_lines',
      ),
      1260,
    );
  });

  test('paying and removing at once never leaves too much paid', () async {
    for (var i = 0; i < 5; i++) {
      final placed = await order({'beer': 2});
      final [removed, paid] = await Future.wait([
        remove(placed, 0, 1, seen: 2),
        pay(760),
      ]);
      expect(removed.isOk, isNot(paid.isOk));
      if (!paid.isOk) {
        expect((await pay(380)).isOk, isTrue);
      }
      expect(await bills(), isEmpty);
    }
  });

  test('the rest of a bill that is paid closes it, with a receipt', () async {
    await pool.execute(
      "UPDATE fiscal_settings SET is_on = true, cash_method_id = '1', "
      "card_method_id = '2'",
    );
    await pool.execute("INSERT INTO fiscal_articles VALUES ('beer', '42')");
    final placed = await order({'beer': 2, 'soup': 1});
    await move(placed, .served);
    await pay(760);
    expect((await remove(placed, 1, 1, seen: 1)).isOk, isTrue);
    expect(await bills(), isEmpty);
    final queue = FiscalQueueRepository(pool);
    final receipt = (await queue.claim())!;
    final (:sale, :problem, detail: _) = await queue.sale(receipt.billId);
    expect(problem, isNull);
    expect(sale!.lines, [(articleId: '42', quantity: 2, unitPrice: 380)]);
    expect(sale.payments, [(methodId: '1', amount: 760)]);
  });

  test('after an undo, the bill can lose what was a mistake', () async {
    final placed = await order({'beer': 2});
    await pay(760);
    final paid = await venue.waiter.call(
      getPaidBills,
      const PaidBillsRequest(),
    );
    final payment = paid.valueOrNull!.bills.single.payments.single;
    await venue.waiter.call(undoPayment, UndoPaymentRequest(payment.id!));
    expect((await remove(placed, 0, 1, seen: 2)).isOk, isTrue);
    expect((await bills()).single.due, _eur(380));
    expect((await pay(380)).isOk, isTrue);
    expect(await bills(), isEmpty);
  });

  test('money that comes online for something removed goes back', () async {
    final token = OrderToken.random();
    final placed = await order({'beer': 2}, token: token);
    final payments = OnlinePaymentRepository(pool);
    final started = await payments.start([
      hashSecretToken(token.value),
    ], _eur(760));
    final id = started.valueOrNull!.id;
    await payments.setTransaction(id, 'a');
    expect((await remove(placed, 0, 1, seen: 2)).isOk, isTrue);
    expect(await payments.settle(id), isTrue);
    final open = (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    expect(open.bills, isEmpty);
    expect(open.moneyBack.single.amount, _eur(380));
  });

  test('without its last item, an order is cancelled', () async {
    final token = OrderToken.random();
    final placed = await order({'beer': 2, 'soup': 1}, token: token);
    // Also once it is served: the guest never got it, or gave it back.
    await move(placed, .served);
    await remove(placed, 1, 1, seen: 1);
    expect((await mine(token)).status, OrderStatus.served);
    for (var i = 0; i < 2; i++) {
      expect((await remove(placed, 0, 2, seen: 2)).isOk, isTrue);
    }
    final now = await mine(token);
    expect(now.status, OrderStatus.cancelled);
    expect(now.lines.single.quantity, 2);
    expect(now.removed.single.name, LocalizedText({'en': 'soup'}));
    expect(await bills(), isEmpty);
    expectRefused(await remove(placed, 0, 1, seen: 1), {'items': 'changed'});
    expect(
      await query('''
SELECT string_agg(status, ' ' ORDER BY id) FROM order_status_changes'''),
      'served cancelled',
    );
  });

  test('an order is ready when only finished parts are left', () async {
    final token = OrderToken.random();
    final placed = await order({'beer': 1, 'soup': 2}, token: token);
    await venue.waiter.call(
      finishTicket,
      FinishTicketRequest(placed.id, station: .bar),
    );
    await remove(placed, 1, 1, seen: 2);
    expect((await mine(token)).status, OrderStatus.accepted);
    await remove(placed, 1, 1, seen: 1);
    expect((await mine(token)).status, OrderStatus.ready);

    // Nothing is ready if nobody has made anything.
    final other = OrderToken.random();
    final fresh = await order({'beer': 1, 'soup': 1}, token: other);
    await remove(fresh, 1, 1, seen: 1);
    expect((await mine(other)).status, OrderStatus.placed);
  });

  group('the stock', () {
    Future<int> bottles() async => (await venue.waiter.call(
      getStock,
      _none,
    )).valueOrNull!.items.single.level.inStock;
    Future<void> count(int inStock) async => await venue.waiter.call(
      countStock,
      CountStockRequest(
        (await venue.waiter.call(getStock, _none)).valueOrNull!.items.single.id,
        StockLevel(inStock: inStock),
      ),
    );
    setUp(() async {
      await venue.boss.call(
        saveStockItem,
        SaveStockItemRequest(
          id: null,
          name: 'Bottles',
          containerMl: null,
          lowAt: 1,
          uses: const [
            StockUseDto(itemId: 'beer', amount: 2),
            StockUseDto(itemId: 'soup', amount: 1),
          ],
        ),
      );
      await count(20);
    });

    test('gets back what nobody has made, and never more', () async {
      final placed = await order({'beer': 3, 'soup': 2});
      expect(await bottles(), 12);
      await remove(placed, 0, 1, seen: 3);
      expect(await bottles(), 14);
      await remove(placed, 0, 1, seen: 2);
      expect(await bottles(), 16);
      // The rest goes back once, although the order gave back parts before.
      await move(placed, .cancelled);
      expect(await bottles(), 20);

      // An admin has changed how much one takes since then.
      final late = await order({'beer': 2, 'soup': 1});
      expect(await bottles(), 15);
      await pool.execute('UPDATE stock_uses SET amount = 100');
      await remove(late, 0, 1, seen: 2);
      expect(await bottles(), 20);
      await move(late, .cancelled);
      expect(await bottles(), 20);
    });

    test('gets back the same, whatever goes first', () async {
      for (final positions in const [
        [0, 1],
        [1, 0],
      ]) {
        final before = await bottles();
        final placed = await order({'beer': 1, 'soup': 1});
        await venue.waiter.call(
          finishTicket,
          FinishTicketRequest(placed.id, station: .bar),
        );
        for (final position in positions) {
          expect((await remove(placed, position, 1, seen: 1)).isOk, isTrue);
        }
        // The beer is poured, and nobody has started the soup.
        expect(await bottles(), before - 2);
      }
    });

    test('keeps what is made or counted', () async {
      final half = await order({'beer': 2, 'soup': 2});
      expect(await bottles(), 14);
      await venue.waiter.call(
        finishTicket,
        FinishTicketRequest(half.id, station: .bar),
      );
      await remove(half, 0, 1, seen: 2);
      expect(await bottles(), 14);
      await remove(half, 1, 1, seen: 2);
      expect(await bottles(), 15, reason: 'The kitchen has not started.');
      await count(9);
      await remove(half, 1, 1, seen: 1);
      expect(await bottles(), 9);

      final served = await order({'beer': 2});
      await move(served, .served);
      expect(await bottles(), 5);
      await remove(served, 0, 1, seen: 2);
      await remove(served, 0, 1, seen: 1);
      expect(await bottles(), 5);
    });
  });

  test('refuses strangers, and what is not there', () async {
    final placed = await order({'beer': 1});
    final guest = await remove(placed, 0, 1, seen: 1, by: venue.guest);
    expect(guest.errorOrNull!.code, ApiErrorCode.unauthorized);
    expectRefused(await remove(placed, 1, 1, seen: 1), {'items': 'changed'});
    expectRefused(await remove(placed, 0, 1, seen: 2), {'items': 'changed'});
    for (final id in ['x\u0000', '00000000-0000-0000-0000-000000000000']) {
      final result = await venue.waiter.call(
        removeOrderItem,
        RemoveOrderItemRequest(orderId: id, position: 0, quantity: 1, seen: 1),
      );
      expect(result.errorOrNull!.code, ApiErrorCode.notFound);
    }
    expect((await bills()).single.total, _eur(380));
    expect(await query('SELECT count(*) FROM order_removals'), 0);
  });

  test('orders from before can lose items, next to an old server', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0040') < 0) {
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
    final before = openDatabase(url);
    addTearDown(before.close);
    await before.executeAll('''
INSERT INTO accounts (email, role) VALUES ('ana@example.com', 'member');
INSERT INTO bills (currency_code, is_takeaway) VALUES ('EUR', true);
INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, 'Eva', sha256('1') FROM bills;
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
  SELECT id, 0, 'beer', '{"en": "Beer"}', 3, 380 FROM orders;
INSERT INTO stock_items (name, in_stock, low_at) VALUES ('Bottles', 7, 0);
INSERT INTO stock_uses (stock_id, item_id, amount)
  SELECT id, 'beer', 1 FROM stock_items;
INSERT INTO stock_changes (stock_id, kind, in_stock, open_ml, order_id)
  SELECT s.id, 'sold', -3, 0, o.id FROM stock_items s, orders o;''');
    final after = await migrated(Directory('migrations'));
    addTearDown(after.close);
    final placed = (await after.orders.open()).orders.single;
    expect(placed.removed, isEmpty);
    final account =
        (await before.execute('SELECT id::text FROM accounts')).single.single!
            as String;
    final removed = await after.orders.removeItem(
      RemoveOrderItemRequest(
        orderId: placed.id,
        position: 0,
        quantity: 1,
        seen: 3,
      ),
      accountId: account,
    );
    expect(removed.isOk, isTrue);
    expect((await after.orders.open()).orders.single.total, _eur(760));
    // How the old server gives back an order that it cancels.
    await before.execute('''
INSERT INTO stock_changes (stock_id, kind, in_stock, open_ml, order_id)
  SELECT s.id, 'returned', 3, 0, o.id FROM stock_items s, orders o''');
    await expectLater(
      before.execute('''
INSERT INTO stock_changes (stock_id, kind, in_stock, open_ml, order_id)
  SELECT s.id, 'returned', 3, 0, o.id FROM stock_items s, orders o'''),
      throwsA(isA<ServerException>()),
    );
  });
}

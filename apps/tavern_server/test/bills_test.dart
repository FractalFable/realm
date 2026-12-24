import 'dart:io';

import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

Money _money(int units, [String currency = 'EUR']) =>
    Money(minorUnits: units, currencyCode: currency);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late Pool<void> pool;
  late Map<String, TableDto> tables;
  setUp(() async {
    venue = await openVenue(postgres);
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    for (final name in ['1', '2']) {
      await venue.boss.call(
        saveTable,
        SaveTableRequest(id: null, name: name, zone: null),
      );
    }
    final list = (await venue.boss.call(getTables, _none)).valueOrNull!.tables;
    tables = {for (final table in list) table.name: table};
    // One item for each price that a test needs.
    for (final (id, price, currency) in [
      ('beer', 380, 'EUR'),
      ('soup', 500, 'EUR'),
      ('water', 0, 'EUR'),
    ]) {
      await pool.execute(
        Sql.named('''
INSERT INTO menu_items
  (id, category_id, position, name, price_minor_units, currency_code,
    allergens)
SELECT @id, id, 1000 + @price::int4, '{"en": "Thing"}', @price::int8,
  @currency, '{}'
FROM menu_categories LIMIT 1'''),
        parameters: {'id': id, 'price': price, 'currency': currency},
      );
    }
  });

  Future<OrderDto> order(String table, Map<String, int> items) async {
    const prices = {'beer': 380, 'soup': 500, 'water': 0};
    final result = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: tables[table]!.code,
        token: .random(),
        items: [
          for (final MapEntry(:key, :value) in items.entries)
            OrderItemRequest(itemId: key, quantity: value),
        ],
        note: null,
        expectedTotal: _money(
          items.entries.fold(0, (sum, e) => sum + prices[e.key]! * e.value),
        ),
      ),
    );
    return result.valueOrNull!;
  }

  Future<List<BillDto>> bills() async =>
      (await venue.waiter.call(getOpenBills, _none)).valueOrNull!.bills;
  Future<ApiResult<void>> pay(
    String billId,
    int amount, {
    PaymentKey? key,
    PaymentMethod method = .cash,
    String currency = 'EUR',
  }) => venue.waiter.call(
    recordPayment,
    RecordPaymentRequest(
      key: key ?? .random(),
      billId: billId,
      method: method,
      amount: _money(amount, currency),
    ),
  );
  Future<ApiResult<void>> move(OrderDto order, OrderStatus status) => venue
      .waiter
      .call(setOrderStatus, SetOrderStatusRequest(order.id, status: status));
  void expectRefused(ApiResult<void> result, Map<String, String> fields) {
    expect(result.errorOrNull?.code, ApiErrorCode.conflict);
    expect(result.errorOrNull?.fieldErrors, fields);
  }

  Future<Object?> query(String sql) async =>
      (await pool.execute(sql)).single.first;

  test('a bill collects orders, and closes once it is paid', () async {
    expect(await bills(), isEmpty);
    final first = await order('2', {'beer': 2});
    final second = await order('2', {'soup': 1});
    await order('1', {'beer': 1});
    final cancelled = await order('2', {'soup': 3});
    await move(cancelled, .cancelled);

    final [one, two] = await bills();
    expect(one.table.table.name, '1');
    expect(two.table.id, tables['2']!.id);
    expect(two.orders, [first, second]);
    expect((two.total, two.due), (_money(1260), _money(1260)));

    expect((await pay(two.id, 1000, method: .card)).isOk, isTrue);
    final part = (await bills()).last;
    final paid = part.payments.single;
    expect((paid.method, paid.amount), (PaymentMethod.card, _money(1000)));
    expect((part.total, part.due), (_money(1260), _money(260)));
    expect((await pay(two.id, 260)).isOk, isTrue);
    expect(await bills(), [one]);

    // The next guests start again.
    final next = await order('2', {'beer': 1});
    expect((await bills()).last.orders, [next]);
    expect(
      await query(
        "SELECT string_agg(method || ' ' || amount_minor_units || ' ' || "
        "email, ', ' ORDER BY p.id) "
        'FROM payment_events p JOIN accounts a ON a.id = account_id',
      ),
      'card 1000 ana@example.com, cash 260 ana@example.com',
    );
  });

  test('shows every table and its spot, without its code', () async {
    const spot = TableSpot(x: 4, y: 2, width: 5, shape: .round);
    await venue.boss.call(
      saveFloorPlan,
      SavePlanRequest({tables['1']!.id: spot}),
    );
    final result = await venue.waiter.call(getOpenBills, _none);
    expect(result.valueOrNull!.tables, [
      for (final name in ['1', '2'])
        BillTableDto(
          id: tables[name]!.id,
          table: GuestTableDto(name: name, zone: null),
          spot: name == '1' ? spot : null,
        ),
    ]);
  });

  test('sending a payment again does not count it twice', () async {
    await order('1', {'beer': 2});
    final bill = (await bills()).single;
    final key = PaymentKey.random();
    final parts = await Future.wait([
      for (var i = 0; i < 5; i++) pay(bill.id, 100, key: key),
    ]);
    expect(parts.every((result) => result.isOk), isTrue);
    expect((await bills()).single.due, _money(660));

    final last = PaymentKey.random();
    expect((await pay(bill.id, 660, key: last)).isOk, isTrue);
    // Also when the bill is closed by now.
    expect((await pay(bill.id, 660, key: last)).isOk, isTrue);
    expect((await pay(bill.id, 100, key: key)).isOk, isTrue);
    for (final other in [
      pay(bill.id, 661, key: last),
      pay(bill.id, 660, key: last, method: .card),
      pay(bill.id, 660, key: last, currency: 'USD'),
      pay('00000000-0000-0000-0000-000000000000', 660, key: last),
    ]) {
      expectRefused(await other, {'key': 'taken'});
    }
    expect(await query('SELECT count(*) FROM payment_events'), 2);
  });

  test('two waiters at once cannot take more than is due', () async {
    await order('1', {'soup': 1});
    final bill = (await bills()).single;
    final results = await Future.wait([
      for (var i = 0; i < 6; i++) pay(bill.id, 200),
    ]);
    expect(results.where((result) => result.isOk), hasLength(2));
    expect((await bills()).single.due, _money(100));
    for (final result in [
      await pay(bill.id, 101),
      await pay(bill.id, 100, currency: 'USD'),
    ]) {
      expectRefused(result, {'amount': 'due'});
    }
    expect((await pay(bill.id, 100)).isOk, isTrue);
    expectRefused(await pay(bill.id, 1), {'amount': 'due'});
  });

  test('paying while guests order loses neither', () async {
    await order('1', {'beer': 1});
    final bill = (await bills()).single;
    await Future.wait([
      pay(bill.id, 380),
      for (var i = 0; i < 6; i++) order('1', {'beer': 1}),
    ]);
    // On this bill or on the next one, each order is somewhere.
    final left = await bills();
    expect(left, hasLength(1));
    expect(left.single.due, _money(6 * 380));
  });

  test('an order that is paid cannot be cancelled', () async {
    final beer = await order('1', {'beer': 1});
    final soup = await order('1', {'soup': 1});
    final bill = (await bills()).single;
    await pay(bill.id, 400);
    expectRefused(await move(soup, .cancelled), {'payments': 'paid'});
    expect((await bills()).single.orders, [beer, soup]);
    expect((await move(beer, .cancelled)).isOk, isTrue);
    expect((await bills()).single.due, _money(100));
    await pay(bill.id, 100);
    // Paid, but not served yet: it stays on the board.
    expectRefused(await move(soup, .cancelled), {'payments': 'paid'});
    expect((await move(soup, .served)).isOk, isTrue);
  });

  test('a bill closes when cancelling leaves nothing to pay', () async {
    final beer = await order('1', {'beer': 1});
    final soup = await order('1', {'soup': 1});
    await pay((await bills()).single.id, 500);
    expect((await move(beer, .cancelled)).isOk, isTrue);
    expect(await bills(), isEmpty);
    expect((await move(soup, .served)).isOk, isTrue);

    await move(await order('1', {'beer': 1}), .cancelled);
    expect(await bills(), isEmpty);
    final gone = await venue.boss.call(
      deleteTable,
      TableIdRequest(tables['1']!.id),
    );
    expect(gone.isOk, isTrue);
  });

  test('a bill that costs nothing closes when all is served', () async {
    final first = await order('1', {'water': 1});
    final second = await order('1', {'water': 2});
    await move(first, .served);
    expect((await bills()).single.due, _money(0));
    await move(second, .served);
    expect(await bills(), isEmpty);
  });

  test('guests see no bills, and unknown bills are not found', () async {
    for (final result in [
      await venue.guest.call(getOpenBills, _none),
      await venue.guest.call(
        recordPayment,
        RecordPaymentRequest(
          key: .random(),
          billId: 'x',
          method: .cash,
          amount: _money(1),
        ),
      ),
    ]) {
      expect(result.errorOrNull?.code, ApiErrorCode.unauthorized);
    }
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      final result = await pay(id, 1);
      expect(result.errorOrNull?.code, ApiErrorCode.notFound);
      expect(result.errorOrNull?.fieldErrors, {'bill': 'unknown'});
    }
  });

  Future<ApiResult<void>> toTable(
    Endpoint<MoveToTableRequest, EmptyPayload> endpoint,
    String id,
    String table,
  ) => venue.waiter.call(
    endpoint,
    MoveToTableRequest(id, tableId: tables[table]!.id),
  );
  Map<String, List<int>> numbers(List<BillDto> bills) => {
    for (final bill in bills)
      bill.table.table.name: [for (final order in bill.orders) order.number],
  };

  test('a bill moves to a free table, and its orders with it', () async {
    final beer = await order('1', {'beer': 1});
    final bill = (await bills()).single;
    await pay(bill.id, 80);
    expect((await toTable(moveBill, bill.id, '1')).isOk, isTrue); // No change.
    expect((await bills()).single.table.table.name, '1');
    expect((await toTable(moveBill, bill.id, '2')).isOk, isTrue);
    final moved = (await bills()).single;
    expect((moved.id, moved.due), (bill.id, _money(300)));
    expect(moved.table.id, tables['2']!.id);
    // The board has to say where the order goes.
    final open = await venue.waiter.call(getOpenOrders, _none);
    expect(open.valueOrNull!.orders.single.id, beer.id);
    expect(open.valueOrNull!.orders.single.table.name, '2');
    // Both tables take orders again.
    await order('1', {'soup': 1});
    await order('2', {'soup': 1});
    expect(numbers(await bills()), {
      '1': [2],
      '2': [1, 3],
    });
  });

  test('two bills become one, whichever has payments', () async {
    for (final paidTable in [null, '1', '2']) {
      await order('1', {'beer': 1});
      await order('2', {'soup': 1});
      final [one, two] = await bills();
      final paid = {'1': one, '2': two}[paidTable];
      if (paid != null) {
        await pay(paid.id, 100);
      }
      expect((await toTable(moveBill, one.id, '2')).isOk, isTrue);
      final bill = (await bills()).single;
      expect(bill.table.table.name, '2');
      final gone = bill.id == one.id ? two.id : one.id;
      final late = await pay(gone, 1); // From a screen that is behind.
      expect(late.errorOrNull?.code, ApiErrorCode.notFound);
      expect(bill.orders, hasLength(2));
      expect(bill.orders.map((order) => order.table.name).toSet(), {'2'});
      expect(bill.openedAt, one.openedAt);
      expect(bill.due, _money(880 - (paid == null ? 0 : 100)));
      expect((await pay(bill.id, bill.due.minorUnits)).isOk, isTrue);
      expect(await bills(), isEmpty);
    }
  });

  test('bills that cannot become one stay as they are', () async {
    await order('1', {'beer': 1});
    await order('2', {'soup': 1});
    final [one, two] = await bills();
    await pay(one.id, 100);
    await pay(two.id, 100);
    final before = await bills();
    expectRefused(await toTable(moveBill, one.id, '2'), {'payments': 'both'});
    expect(await bills(), before);

    await pool.execute(
      Sql.named("UPDATE bills SET currency_code = 'USD' WHERE id = @id:uuid"),
      parameters: {'id': two.id},
    );
    final beer = one.orders.single.id;
    await order('1', {'soup': 1});
    for (final (endpoint, id) in [(moveBill, one.id), (moveOrder, beer)]) {
      expectRefused(await toTable(endpoint, id, '2'), {'bill': 'currency'});
    }
  });

  test('an order moves to the bill of another table', () async {
    final beer = await order('1', {'beer': 1});
    final soup = await order('1', {'soup': 1});
    expect((await toTable(moveOrder, soup.id, '2')).isOk, isTrue);
    expect(numbers(await bills()), {
      '1': [1],
      '2': [2],
    });
    expect((await bills()).last.orders.single.table.name, '2');
    expect((await toTable(moveOrder, beer.id, '2')).isOk, isTrue);
    expect(numbers(await bills()), {
      '2': [1, 2],
    });
    expect(await query('SELECT count(*) FROM bills'), 1); // None left empty.
  });

  test('an order that is paid stays, and the rest can settle a bill', () async {
    final beer = await order('1', {'beer': 1});
    final soup = await order('1', {'soup': 1});
    await pay((await bills()).single.id, 500);
    expectRefused(await toTable(moveOrder, soup.id, '2'), {'payments': 'paid'});
    expect(numbers(await bills()).keys, ['1']); // No empty bill at table 2.
    expect((await toTable(moveOrder, beer.id, '2')).isOk, isTrue);
    expect(numbers(await bills()), {
      '2': [1],
    });
    // The soup is on a closed bill now.
    expectRefused(await toTable(moveOrder, soup.id, '2'), {});
  });

  test('a served order that costs nothing opens no bill', () async {
    await order('1', {'beer': 1});
    final water = await order('1', {'water': 1});
    await move(water, .served);
    expect((await toTable(moveOrder, water.id, '2')).isOk, isTrue);
    expect(numbers(await bills()), {
      '1': [1],
    });
  });

  test('moving, paying and ordering at once keeps every order', () async {
    for (var i = 0; i < 4; i++) {
      await order('1', {'beer': 1});
      await order('2', {'beer': 1});
    }
    final [one, two] = await bills();
    final changes = await Future.wait([
      toTable(moveBill, one.id, '2'),
      toTable(moveBill, two.id, '1'),
      for (final order in one.orders) toTable(moveOrder, order.id, '2'),
      for (final order in two.orders) toTable(moveOrder, order.id, '1'),
      pay(one.id, 380),
      pay(two.id, 380),
      for (final table in ['1', '2'])
        for (var i = 0; i < 3; i++)
          order(table, {'beer': 1}).then(Ok<OrderDto, ApiError>.new),
    ]);
    // Somebody else may have been faster, but nothing ever breaks.
    expect(
      changes.map((result) => result.errorOrNull?.code).toSet(),
      everyElement(anyOf(isNull, ApiErrorCode.conflict, ApiErrorCode.notFound)),
    );
    final paid = await query(
      'SELECT coalesce(sum(amount_minor_units), 0)::int8 FROM payment_events',
    );
    expect(
      (await bills()).fold(0, (sum, bill) => sum + bill.due.minorUnits),
      14 * 380 - (paid! as int),
    );
  });

  test('refuses to move what is not there', () async {
    final beer = await order('1', {'beer': 1});
    final bill = (await bills()).single;
    const nowhere = '00000000-0000-0000-0000-000000000000';
    for (final (endpoint, id) in [(moveBill, bill.id), (moveOrder, beer.id)]) {
      for (final request in [
        const MoveToTableRequest('x', tableId: nowhere),
        MoveToTableRequest(id, tableId: 'x'),
        MoveToTableRequest(id, tableId: nowhere),
        MoveToTableRequest(nowhere, tableId: tables['2']!.id),
      ]) {
        final result = await venue.waiter.call(endpoint, request);
        expect(result.errorOrNull?.code, ApiErrorCode.notFound);
      }
      final asGuest = await venue.guest.call(
        endpoint,
        MoveToTableRequest(id, tableId: tables['2']!.id),
      );
      expect(asGuest.errorOrNull?.code, ApiErrorCode.unauthorized);
    }
    final soup = await order('1', {'soup': 1});
    await move(soup, .cancelled);
    expectRefused(await toTable(moveOrder, soup.id, '2'), {});
    await pay(bill.id, 380);
    expectRefused(await toTable(moveBill, bill.id, '2'), {});
  });

  test('payments cannot be changed or removed', () async {
    await order('1', {'beer': 1});
    await pay((await bills()).single.id, 100);
    for (final sql in [
      'UPDATE payment_events SET amount_minor_units = 1',
      'DELETE FROM payment_events',
      'TRUNCATE payment_events',
      'DELETE FROM accounts',
    ]) {
      await expectLater(pool.execute(sql), throwsA(isA<ServerException>()));
    }
    expect((await bills()).single.due, _money(280));
  });

  test('the migration closes old bills with nothing to pay', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = openDatabase(url);
    addTearDown(old.close);
    final all = MigrationSource.fromDirectory(
      'tavern',
      Directory('migrations'),
    );
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    final before = await Directory.systemTemp.createTemp('realm_bills_');
    addTearDown(() => before.delete(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0008') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    await migrate(old, [auth, MigrationSource.fromDirectory('tavern', before)]);
    await old.execute('''
WITH t AS (
  INSERT INTO venue_tables (name, code)
  SELECT 'T' || n, 'code-number-' || n FROM generate_series(1, 4) n
  RETURNING id, name
), b AS (
  INSERT INTO bills (id, table_id, currency_code)
  SELECT gen_random_uuid(), id, 'EUR' FROM t RETURNING id, table_id
), o AS (
  INSERT INTO orders (bill_id, table_name, token_hash, status)
  SELECT b.id, t.name, sha256(t.name::text::bytea),
    CASE t.name WHEN 'T1' THEN 'cancelled' WHEN 'T3' THEN 'placed'
      ELSE 'served' END
  FROM b JOIN t ON t.id = b.table_id RETURNING id, table_name
)
INSERT INTO order_lines
SELECT id, 0, 'beer', '{"en": "Beer"}', 1,
  CASE WHEN table_name IN ('T2', 'T3') THEN 0 ELSE 380 END
FROM o''');
    await migrate(old, [auth, all]);
    final open = await old.execute('''
SELECT name::text FROM bills JOIN venue_tables t ON t.id = table_id
WHERE closed_at IS NULL ORDER BY name''');
    // T1 was cancelled, and T2 was free and served.
    expect(open.map((row) => row.single), ['T3', 'T4']);
  });
}

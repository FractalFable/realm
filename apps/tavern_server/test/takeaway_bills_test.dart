import 'dart:io';

import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'fake_besteron.dart';
import 'open_venue.dart';

const _none = EmptyPayload();
const _eva = GuestTableDto(name: 'Eva', zone: null, isTakeaway: true);
final _price = Money(minorUnits: 500, currencyCode: 'EUR');

/// What Eva's app keeps for each of her two orders.
final _tokens = [for (var i = 0; i < 2; i++) OrderToken.random()];

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late FakeBesteron besteron;
  setUp(() async {
    besteron = await FakeBesteron.start();
    addTearDown(besteron.close);
    venue = await openVenue(
      postgres,
      environment: const {'PAYMENTS_API_KEY': FakeBesteron.key},
      publicUrl: Uri.parse('https://example.com'),
      besteron: besteron.address,
    );
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    // Table 1 has a bill too, and Eva has two.
    await pool.executeAll('''
INSERT INTO venue_tables (name, code) VALUES ('1', 'code-number-1');
INSERT INTO bills (table_id, currency_code) SELECT id, 'EUR' FROM venue_tables;
INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, '1', sha256('1') FROM bills;''');
    for (final token in _tokens) {
      await pool.execute(
        Sql.named('''
WITH b AS (
  INSERT INTO bills (is_takeaway, currency_code) VALUES (true, 'EUR')
  RETURNING id
)
INSERT INTO orders (bill_id, table_name, token_hash)
SELECT id, 'Eva', @hash:bytea FROM b'''),
        parameters: {'hash': hashSecretToken(token.value)},
      );
    }
    await pool.execute('''
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
SELECT id, 0, 'soup', '{"en": "Soup"}', 1, 500 FROM orders''');
  });

  Future<OpenBillsDto> open() async =>
      (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
  Future<PaidBillDto> paid() async => (await venue.waiter.call(
    getPaidBills,
    const PaidBillsRequest(),
  )).valueOrNull!.bills.single;
  Future<void> payCash(BillDto bill) async {
    final result = await venue.waiter.call(
      recordPayment,
      RecordPaymentRequest(
        key: .random(),
        billId: bill.id,
        method: .cash,
        amount: bill.due,
      ),
    );
    expect(result.isOk, isTrue);
  }

  test('staff see who collects an order everywhere', () async {
    final orders = await venue.waiter.call(getOpenOrders, _none);
    expect(
      [for (final order in orders.valueOrNull!.orders) order.table],
      const [GuestTableDto(name: '1', zone: null), _eva, _eva],
    );
    final tickets = await venue.waiter.call(getOpenTickets, _none);
    expect(tickets.valueOrNull!.tickets.last.table, _eva);
    final mine = await venue.guest.call(getMyOrders, MyOrdersRequest(_tokens));
    expect(mine.valueOrNull!.orders.first.table, _eva);
  });

  test('takeaway bills are paid like others, and open again', () async {
    final [atTable, first, second] = (await open()).bills;
    expect(atTable.table.table.isTakeaway, isFalse);
    expect(first.table, BillTableDto(id: first.id, table: _eva));
    expect((first.total, first.due), (_price, _price));
    expect(second.table.table, _eva);

    await payCash(first);
    expect((await open()).bills, [atTable, second]);
    final PaidBillDto(:id, :table, :payments) = await paid();
    expect((id, table), (first.id, _eva));

    final undone = await venue.waiter.call(
      undoPayment,
      UndoPaymentRequest(payments.single.id!),
    );
    expect(undone.isOk, isTrue);
    expect((await open()).bills, [atTable, first, second]);
  });

  test('a cancelled order leaves no open bill', () async {
    final bills = (await open()).bills;
    await venue.waiter.call(
      setOrderStatus,
      SetOrderStatusRequest(bills.last.orders.single.id, status: .cancelled),
    );
    expect((await open()).bills, bills.take(2));
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final left = await pool.execute(
      'SELECT count(*)::int4 FROM bills WHERE closed_at IS NULL',
    );
    expect(left.single.single, 2);
  });

  test('it has no table to move from', () async {
    final OpenBillsDto(:tables, :bills) = await open();
    for (final (endpoint, id) in [
      (moveBill, bills.last.id),
      (moveOrder, bills.last.orders.single.id),
    ]) {
      final result = await venue.waiter.call(
        endpoint,
        MoveToTableRequest(id, tableId: tables.single.id),
      );
      expect(result.errorOrNull?.fieldErrors, {'bill': 'takeaway'});
    }
    expect((await open()).bills, bills);
  });

  test('a guest pays online, and comes back without a table', () async {
    final me = MyOrdersRequest([_tokens.last]);
    Future<GuestBillDto?> mine() async =>
        (await venue.guest.call(getMyBill, me)).valueOrNull!.bill;
    Future<void> start(OrderToken token) async {
      final started = await venue.guest.call(
        startOnlinePayment,
        StartOnlinePaymentRequest(
          tokens: [token],
          amount: _price,
          email: 'guest@example.com',
          languageCode: 'sl',
        ),
      );
      expect(started.isOk, isTrue);
    }

    expect(
      await mine(),
      GuestBillDto(total: _price, due: _price, isTakeaway: true),
    );
    await start(_tokens.last);
    final intent = besteron.intents['transaction-1']!;
    expect(
      intent['callback'],
      containsPair('returnUrl', 'https://example.com/'),
    );
    besteron.statuses['transaction-1'] = 'Completed';
    expect((await mine())!.onlinePayment, OnlinePaymentStatus.paid);
    expect((await paid()).table, _eva);

    // Eva pays the other one twice, so staff owe her money.
    await start(_tokens.first);
    await payCash((await open()).bills.last);
    besteron.statuses['transaction-2'] = 'Completed';
    await venue.guest.call(getMyBill, MyOrdersRequest([_tokens.first]));
    expect((await open()).moneyBack.single.table, _eva);
  });

  test('bills from before belong to tables', () async {
    final before = Directory.systemTemp.createTempSync('tavern_migrations_');
    addTearDown(() => before.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0025') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    final old = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(old.close);
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    await migrate(old, [auth, MigrationSource.fromDirectory('tavern', before)]);
    await old.executeAll('''
INSERT INTO venue_tables (name, code)
  SELECT n, 'code-number-' || n FROM generate_series(1, 2) n;
INSERT INTO bills (table_id, currency_code) SELECT id, 'EUR' FROM venue_tables;
UPDATE bills SET closed_at = now() WHERE table_id =
  (SELECT id FROM venue_tables WHERE name = '1');
DELETE FROM venue_tables WHERE name = '1';''');
    await migrate(old, [
      auth,
      MigrationSource.fromDirectory('tavern', Directory('migrations')),
    ]);
    final rows = await old.execute(
      'SELECT is_takeaway, table_id IS NULL FROM bills ORDER BY closed_at',
    );
    expect(rows, [
      [false, true],
      [false, false],
    ]);
    for (final bad in [
      "INSERT INTO bills (currency_code) VALUES ('EUR')",
      'UPDATE bills SET is_takeaway = true WHERE table_id IS NOT NULL',
    ]) {
      await expectLater(old.execute(bad), throwsA(isA<ServerException>()));
    }
  });
}

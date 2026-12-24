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

import 'open_venue.dart';

const _none = EmptyPayload();

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  group('in a venue', () {
    late OpenVenue venue;
    late Pool<void> pool;
    late Map<String, BillTableDto> tables;
    setUp(() async {
      venue = await openVenue(postgres);
      pool = openDatabase(venue.databaseUrl);
      addTearDown(pool.close);
      // Table 1 has ordered two beers.
      await pool.executeAll('''
INSERT INTO venue_tables (name, code)
  SELECT n, 'code-number-' || n FROM generate_series(1, 2) n;
INSERT INTO bills (table_id, currency_code)
  SELECT id, 'EUR' FROM venue_tables WHERE name = '1';
INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, '1', sha256('1') FROM bills;
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
  SELECT id, 0, 'beer', '{"en": "Beer"}', 2, 500 FROM orders;
UPDATE fiscal_settings SET cash_method_id = '1', card_method_id = '2',
  is_on = true;
INSERT INTO fiscal_articles VALUES ('beer', '42');''');
      final open = await venue.waiter.call(getOpenBills, _none);
      tables = {for (final t in open.valueOrNull!.tables) t.table.name: t};
    });

    Future<BillDto> bill() async => (await venue.waiter.call(
      getOpenBills,
      _none,
    )).valueOrNull!.bills.single;

    /// Takes money for the only open bill.
    Future<void> pay(int amount, [PaymentMethod method = .cash]) async {
      final result = await venue.waiter.call(
        recordPayment,
        RecordPaymentRequest(
          key: .random(),
          billId: (await bill()).id,
          method: method,
          amount: _eur(amount),
        ),
      );
      expect(result.isOk, isTrue);
    }

    /// Adds a row about the newest payment.
    Future<void> reverse(String kind, int amount) => pool.execute(
      Sql.named('''
INSERT INTO payment_events
  (key, bill_id, method, amount_minor_units, account_id, kind, payment_id, reason)
SELECT left(translate(gen_random_uuid()::text, '-', ''), 22), bill_id, method,
  -@amount::int8, account_id, @kind::text, id,
  CASE @kind::text WHEN 'refund' THEN 'Cold' END
FROM payment_events WHERE kind = 'payment' ORDER BY id DESC LIMIT 1'''),
      parameters: {'kind': kind, 'amount': amount},
    );

    test('an undone payment is due again, and counts nowhere', () async {
      await pay(300);
      await pay(200, .card);
      await reverse('undo', 200);
      final open = await bill();
      expect(open.due, _eur(700));
      expect(open.payments.map((p) => p.amount), [_eur(300)]);

      final takings = await venue.waiter.call(getOpenTakings, _none);
      final own = takings.valueOrNull!.own!;
      expect((own.cash, own.card, own.payments), (_eur(300), _eur(0), 1));

      final now = DateTime.now().toUtc();
      final sales = await venue.boss.call(
        getSalesStatistics,
        SalesStatisticsRequest([
          now.subtract(const Duration(hours: 12)),
          now.add(const Duration(hours: 12)),
        ]),
      );
      expect(sales.valueOrNull!.currencies.single.payments, {
        PaymentMethod.cash: 300,
      });
    });

    test('a bill keeps its payments, also when they are undone', () async {
      await pay(300);
      await reverse('undo', 300);
      final first = await bill();
      final order = first.orders.single;
      final away = await venue.waiter.call(
        moveOrder,
        MoveToTableRequest(order.id, tableId: tables['2']!.id),
      );
      expect(away.isOk, isTrue);
      final second = await bill();
      expect((second.table, second.due), (tables['2'], _eur(1000)));
      // The first one is over, without anything for the tax office.
      final rows = await pool.execute(
        Sql.named('''
SELECT closed_at IS NOT NULL, (SELECT count(*) FROM fiscal_receipts)
FROM bills WHERE id = @id:uuid'''),
        parameters: {'id': first.id},
      );
      expect(rows.single, [true, 0]);
    });

    test('bills become the one that ever had a payment', () async {
      await pay(300);
      await reverse('undo', 300);
      final paid = await bill();
      await pool.executeAll('''
INSERT INTO bills (table_id, currency_code)
  SELECT id, 'EUR' FROM venue_tables WHERE name = '2';
INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT b.id, '2', sha256('2') FROM bills b JOIN venue_tables t
  ON t.id = b.table_id WHERE t.name = '2';
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
  SELECT id, 0, 'beer', '{"en": "Beer"}', 1, 500 FROM orders
  WHERE table_name = '2';''');
      final moved = await venue.waiter.call(
        moveBill,
        MoveToTableRequest(paid.id, tableId: tables['2']!.id),
      );
      expect(moved.isOk, isTrue);
      final one = await bill();
      expect((one.id, one.table), (paid.id, tables['2']));
      expect(one.orders, hasLength(2));
    });

    test('a refund changes neither the bill nor its receipt', () async {
      await pay(400, .card);
      await reverse('undo', 400);
      await pay(1000);
      final billId =
          (await pool.execute(
                'SELECT id::text FROM bills WHERE closed_at IS NOT NULL',
              )).single.single!
              as String;
      await reverse('refund', 250);
      final sale = (await FiscalQueueRepository(pool).sale(billId)).sale!;
      expect(sale.payments, [(methodId: '1', amount: 1000)]);
      final receipts = await venue.waiter.call(getFiscalReceipts, _none);
      expect(receipts.valueOrNull!.receipts.single.total, _eur(1000));
      // The guests have paid for it, whatever they got back.
      final cancelled = await venue.waiter.call(
        setOrderStatus,
        SetOrderStatusRequest(
          (await pool.execute('SELECT id::text FROM orders')).single.single!
              as String,
          status: .cancelled,
        ),
      );
      expect(cancelled.errorOrNull?.fieldErrors, {'payments': 'paid'});
    });

    test('a refund does not make more due on an open bill', () async {
      await pay(300);
      await reverse('refund', 100);
      final open = await bill();
      expect(open.due, _eur(700));
      expect(open.payments.single.amount, _eur(300));
      await pay(700);
    });

    test('says what was paid, and what can be undone', () async {
      await pay(400, .card);
      await reverse('undo', 400);
      await pay(300, .card);
      await reverse('refund', 50);
      expect((await bill()).payments.single.canUndo, isFalse);
      await pay(700);
      final paid = await venue.waiter.call(
        getPaidBills,
        const PaidBillsRequest(),
      );
      final one = paid.valueOrNull!.bills.single;
      expect((one.table.name, one.total), ('1', _eur(1000)));
      expect(
        [for (final p in one.payments) (p.method, p.amount, p.canUndo)],
        [
          (PaymentMethod.card, _eur(300), false),
          (PaymentMethod.cash, _eur(700), true),
        ],
      );
      final guest = await venue.guest.call(
        getPaidBills,
        const PaidBillsRequest(),
      );
      expect(guest.errorOrNull?.code, ApiErrorCode.unauthorized);
    });

    test('paid bills come in pages, the last one first', () async {
      const count = BillRepository.paidPageSize + 2;
      await pool.execute('DELETE FROM order_lines');
      await pool.execute('DELETE FROM orders');
      await pool.execute('DELETE FROM bills');
      await pool.executeAll('''
INSERT INTO bills (currency_code, opened_at, closed_at)
  SELECT 'EUR', '2030-01-01', '2030-01-01'::timestamptz + n * interval '1 hour'
  FROM generate_series(1, $count) n;
INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, 'T', sha256(id::text::bytea) FROM bills;
INSERT INTO payment_events (key, bill_id, method, amount_minor_units)
  SELECT left(translate(id::text, '-', ''), 22), id, 'online', 100 FROM bills;
INSERT INTO bills (currency_code, closed_at) VALUES ('EUR', now());''');
      Future<PaidBillsDto> page(String? after) async =>
          (await venue.waiter.call(
            getPaidBills,
            PaidBillsRequest(after: after),
          )).valueOrNull!;
      final first = await page(null);
      final second = await page(first.bills.last.id);
      expect((first.hasMore, second.hasMore), (true, false));
      final times = [
        for (final bill in [...first.bills, ...second.bills]) bill.closedAt,
      ];
      expect(times, hasLength(count));
      expect(times, [...times]..sort((a, b) => b.compareTo(a)));
      expect((await page('nonsense')).bills, isEmpty);
    });

    test('the database refuses rows that make no sense', () async {
      await pay(300);
      await expectLater(reverse('undo', 100), throwsA(isA<ServerException>()));
      await reverse('undo', 300);
      await expectLater(reverse('undo', 300), throwsA(isA<ServerException>()));
      await expectLater(reverse('refund', 1), throwsA(isA<ServerException>()));
      await pay(300);
      await reverse('refund', 200);
      for (final (kind, amount) in [
        ('undo', 300), // Some of it went back already.
        ('undo', 100),
        ('refund', 101),
        ('payment', 300),
        ('refund', -300),
        ('refund', 0),
        ('gift', 300),
      ]) {
        await expectLater(
          reverse(kind, amount),
          throwsA(isA<ServerException>()),
          reason: '$kind $amount',
        );
      }
    });
  });

  test('payments from before stay as they were', () async {
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0020') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    await migrate(pool, [auth, MigrationSource.fromDirectory('tavern', old)]);
    await pool.executeAll('''
INSERT INTO accounts (email, role) VALUES ('ana@example.com', 'member');
INSERT INTO bills (currency_code, closed_at) VALUES ('EUR', now());
INSERT INTO payment_events (key, bill_id, method, amount_minor_units, account_id)
  SELECT repeat('a', 22), b.id, 'cash', 500, a.id FROM bills b, accounts a;
INSERT INTO payment_events (key, bill_id, method, amount_minor_units)
  SELECT repeat('b', 22), id, 'online', 700 FROM bills;''');
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('tavern', Directory('migrations')),
    ]);
    expect(
      await pool.execute(
        'SELECT method, amount_minor_units, kind, payment_id, reason '
        'FROM payment_events ORDER BY id',
      ),
      [
        ['cash', 500, 'payment', null, null],
        ['online', 700, 'payment', null, null],
      ],
    );
  });
}

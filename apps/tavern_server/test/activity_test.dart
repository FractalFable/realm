import 'package:postgres/postgres.dart' hide Endpoint;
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

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late Pool<void> pool;
  setUp(() async {
    venue = await openVenue(postgres);
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    // Such as that the admin has added Ana.
    await pool.execute('DELETE FROM staff_changes');
    // Table 1 has ordered two beers and a soup, and then another beer.
    await pool.executeAll(
      '''
INSERT INTO venue_tables (name, zone, code) VALUES ('1', 'Bar', 'code-number-1');
INSERT INTO bills (table_id, currency_code) SELECT id, 'EUR' FROM venue_tables;
INSERT INTO orders (bill_id, table_name, table_zone, token_hash)
  SELECT id, '1', 'Bar', sha256(n::text::bytea) FROM bills, generate_series(1, 2) n;
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
  SELECT id, 0, 'beer', '{"en": "Beer"}'::jsonb, CASE number WHEN 1 THEN 2 ELSE 1 END,
    500 FROM orders
  UNION ALL
  SELECT id, 1, 'soup', '{"en": "Soup"}'::jsonb, 1, 700 FROM orders WHERE number = 1;''',
    );
  });

  Future<BillDto> bill() async =>
      (await venue.waiter.call(getOpenBills, _none)).valueOrNull!.bills.single;

  Future<ActivityLogDto> log({
    ActivityGroup? group,
    String? accountId,
    String? after,
  }) async => (await venue.boss.call(
    getActivityLog,
    ActivityLogRequest(group: group, accountId: accountId, after: after),
  )).valueOrNull!;

  Future<void> discount(int percent, {bool all = true, Browser? by}) async {
    final now = await bill();
    final lines = [
      for (final order in now.orders)
        for (final line in order.lines)
          (orderId: order.id, position: line.position!),
    ];
    final result = await (by ?? venue.waiter).call(
      discountBill,
      DiscountBillRequest(
        billId: now.id,
        lines: all ? lines : [lines.first],
        percentOff: percent,
        seenTotal: now.total,
      ),
    );
    expect(result.isOk, isTrue);
  }

  Future<void> remove(OrderDto order, int position, int seen) async {
    final result = await venue.waiter.call(
      removeOrderItem,
      RemoveOrderItemRequest(
        orderId: order.id,
        position: position,
        quantity: 1,
        seen: seen,
      ),
    );
    expect(result.isOk, isTrue);
  }

  const table = GuestTableDto(name: '1', zone: 'Bar');

  test('says who gave a discount, once for the whole bill', () async {
    await discount(10);
    await discount(0, all: false, by: venue.boss);
    final entries = (await log()).entries;
    expect(entries, [
      ActivityDto(
        id: 'discount:4',
        kind: .discount,
        at: entries[0].at,
        by: 'boss@example.com',
        table: table,
        amount: _eur(100),
        percentOff: 0,
        quantity: 2,
        item: LocalizedText(const {'en': 'Beer'}),
      ),
      ActivityDto(
        id: 'discount:1',
        kind: .discount,
        at: entries[1].at,
        by: 'Ana',
        table: table,
        amount: _eur(-100 - 70 - 50),
        percentOff: 10,
        quantity: 4,
      ),
    ]);
    // What changed is what the bill lost.
    expect((await bill()).total, _eur(2200 - 220 + 100));
    expect(DateTime.now().difference(entries.first.at).inMinutes, 0);
  });

  test('a discount keeps its name after the item is gone', () async {
    final [first, _] = (await bill()).orders;
    final result = await venue.waiter.call(
      discountBill,
      DiscountBillRequest(
        billId: (await bill()).id,
        lines: [(orderId: first.id, position: 1)],
        percentOff: 50,
        seenTotal: _eur(2200),
      ),
    );
    expect(result.isOk, isTrue);
    await remove(first, 1, 1);
    final [removal, discount] = (await log()).entries;
    expect(removal.kind, ActivityKind.itemRemoved);
    expect((removal.amount, removal.quantity), (_eur(-350), 1));
    expect(discount.item, LocalizedText(const {'en': 'Soup'}));
  });

  test('removals and cancelled orders, and never both for one', () async {
    final [first, second] = (await bill()).orders;
    await remove(second, 0, 1); // Its only item, so it is cancelled.
    expect(
      await pool.execute("SELECT 1 FROM orders WHERE status = 'cancelled'"),
      hasLength(1),
    );
    final cancel = await venue.waiter.call(
      setOrderStatus,
      SetOrderStatusRequest(first.id, status: .cancelled),
    );
    expect(cancel.isOk, isTrue);
    final entries = (await log(group: .removals)).entries;
    expect(
      [
        for (final e in entries)
          (e.kind, e.orderNumber, e.amount, e.by, e.table),
      ],
      [
        (ActivityKind.orderCancelled, 1, _eur(-1700), 'Ana', table),
        (ActivityKind.itemRemoved, 2, _eur(-500), 'Ana', table),
      ],
    );
    expect((await log(group: .discounts)).entries, isEmpty);
  });

  test('money that went back, and work in the till', () async {
    await pool.execute('''
UPDATE fiscal_settings SET is_on = true, cash_method_id = '1',
  card_method_id = '2' ''');
    Future<int> pay() async {
      final now = await bill();
      final result = await venue.waiter.call(
        recordPayment,
        RecordPaymentRequest(
          key: .random(),
          billId: now.id,
          method: .card,
          amount: now.due,
        ),
      );
      expect(result.isOk, isTrue);
      final ids = await pool.execute('SELECT max(id) FROM payment_events');
      return ids.single.single! as int;
    }

    final undone = await venue.waiter.call(
      undoPayment,
      UndoPaymentRequest(await pay()),
    );
    expect(undone.isOk, isTrue);
    final refunded = await venue.boss.call(
      refundPayment,
      RefundPaymentRequest(
        key: .random(),
        paymentId: await pay(),
        method: .cash,
        amount: _eur(300),
        reason: 'Cold soup',
      ),
    );
    expect(refunded.isOk, isTrue);
    // The till, and a payment from online that was no longer due.
    await pool.executeAll('''
UPDATE fiscal_receipts SET status = 'byHand', finished_at = now(),
  account_id = (SELECT account_id FROM staff_profiles WHERE display_name = 'Ana');
INSERT INTO fiscal_corrections (bill_id, kind, amount_minor_units, done_at, done_by)
  SELECT id, 'refund', 300, now(), (SELECT account_id FROM staff_profiles
    WHERE display_name = 'Ana') FROM bills;
INSERT INTO fiscal_corrections (bill_id, kind, amount_minor_units)
  SELECT id, 'refund', 1 FROM bills; -- Still to do.
INSERT INTO online_payments (bill_id, order_id, table_name, amount_minor_units,
    transaction_id, status, expires_at, paid_at, excess_minor_units, returned_at)
  SELECT bill_id, id, 'Old name', 900, 't', 'paid', now() + interval '1 hour',
    now(), 200, now() FROM orders WHERE number = 1;''');
    final entries = (await log(group: .money)).entries;
    expect(
      {
        for (final e in entries)
          e.kind: (e.amount, e.by, e.method, e.reason, e.table?.name),
      },
      {
        ActivityKind.excessReturned: (_eur(-200), null, null, null, 'Old name'),
        ActivityKind.receiptByHand: (_eur(2200), 'Ana', null, null, '1'),
        ActivityKind.receiptCorrected: (_eur(300), 'Ana', null, null, '1'),
        ActivityKind.refund: (
          _eur(-300),
          'boss@example.com',
          PaymentMethod.cash,
          'Cold soup',
          '1',
        ),
        ActivityKind.paymentUndone: (
          _eur(-2200),
          'Ana',
          PaymentMethod.card,
          null,
          '1',
        ),
      },
    );
    expect(entries, hasLength(5)); // Payments themselves are not in it.

    // Cancelling what was refunded changes nothing about the receipt, and does
    // not count the money again.
    final back = await venue.boss.call(
      refundPayment,
      RefundPaymentRequest(
        key: .random(),
        paymentId:
            (await pool.execute(
                  "SELECT max(id) FROM payment_events WHERE kind = 'payment'",
                )).single.single!
                as int,
        method: .cash,
        amount: _eur(1900),
        reason: 'Closed early',
      ),
    );
    expect(back.isOk, isTrue);
    for (final row in await pool.execute('SELECT id::text FROM orders')) {
      final result = await venue.waiter.call(
        setOrderStatus,
        SetOrderStatusRequest(row.single! as String, status: .cancelled),
      );
      expect(result.isOk, isTrue);
    }
    final later = (await log()).entries;
    ActivityDto only(ActivityKind kind) =>
        later.singleWhere((entry) => entry.kind == kind);
    expect(only(.receiptByHand).amount, _eur(2200));
    final cancelled = later.where((entry) => entry.kind == .orderCancelled);
    expect(cancelled.map((entry) => entry.amount), [null, null]);
  });

  test('the stock and the keys', () async {
    final saved = await venue.boss.call(
      saveStockItem,
      SaveStockItemRequest(
        id: null,
        name: 'Lager keg',
        containerMl: 50000,
        lowAt: 1,
        uses: const [],
      ),
    );
    expect(saved.isOk, isTrue);
    final list = await venue.boss.call(getStock, _none);
    final id = list.valueOrNull!.items.single.id;
    for (final result in [
      await venue.waiter.call(receiveStock, ReceiveStockRequest(id, count: 3)),
      await venue.waiter.call(
        openContainer,
        OpenContainerRequest(id, inStock: 3),
      ),
      await venue.waiter.call(
        countStock,
        CountStockRequest(id, const StockLevel(inStock: 1, openMl: 40000)),
      ),
    ]) {
      expect(result.isOk, isTrue);
    }
    await pool.execute(
      '''
INSERT INTO integration_credential_changes (provider, change, account_id)
SELECT 'payments', change, id FROM accounts,
  unnest(ARRAY['saved', 'deleted']) change WHERE email = 'boss@example.com' ''',
    );
    expect(
      [
        for (final e in (await log(group: .stock)).entries)
          (e.kind, e.stockName, e.stockChange, e.isPoured, e.by),
      ],
      [
        (
          ActivityKind.stockCounted,
          'Lager keg',
          const StockLevel(inStock: -1, openMl: -10000),
          true,
          'Ana',
        ),
        (
          ActivityKind.stockOpened,
          'Lager keg',
          const StockLevel(inStock: -1, openMl: 50000),
          true,
          'Ana',
        ),
        (
          ActivityKind.stockReceived,
          'Lager keg',
          const StockLevel(inStock: 3),
          true,
          'Ana',
        ),
      ],
    );
    final keys = (await log(group: .keys)).entries;
    expect(
      {for (final e in keys) e.kind},
      {ActivityKind.keySaved, ActivityKind.keyDeleted},
    );
    expect(keys.every((e) => e.provider == .payments), isTrue);
    expect((await log()).entries, hasLength(5));
  });

  test('goes on where it stopped, also within one moment', () async {
    // Many of the same moment, from two tables.
    await pool.execute('''
INSERT INTO integration_credential_changes (provider, change, changed_at)
SELECT 'email', 'saved', '2029-01-01 00:00:00.000001Z'
FROM generate_series(1, 70)''');
    await pool.execute('''
INSERT INTO order_discounts (order_id, position, percent_off, quantity,
  old_price_minor_units, new_price_minor_units, given_at)
SELECT id, 0, n, 1, 500, 400, '2029-01-01 00:00:00.000001Z'
FROM orders, generate_series(1, 60) n WHERE number = 1''');
    final seen = <String>[];
    String? after;
    var pages = 0;
    do {
      final page = await log(after: after);
      seen.addAll(page.entries.map((entry) => entry.id));
      after = page.next;
      pages++;
    } while (after != null);
    expect(pages, 3);
    expect(seen, hasLength(130));
    expect(seen.toSet(), hasLength(130));
    // Exactly one full part has nothing after it.
    await pool.execute('DELETE FROM order_discounts');
    await pool.execute(
      '''
DELETE FROM integration_credential_changes WHERE id > ${ActivityRepository.pageSize}''',
    );
    final full = await log();
    expect(full.entries, hasLength(ActivityRepository.pageSize));
    expect(full.next, isNull);
  });

  test('can show one person', () async {
    await discount(10);
    await discount(20, by: venue.boss);
    final people = (await log()).people;
    expect(people.map((person) => person.name), ['Ana', 'boss@example.com']);
    for (final person in people) {
      final entries = (await log(accountId: person.accountId)).entries;
      expect(entries.single.by, person.name);
    }
    expect((await log(accountId: 'nobody')).entries, isEmpty);
  });

  test('only admins see it, and only with a real place to go on', () async {
    for (final (who, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      final result = await who.call(getActivityLog, const ActivityLogRequest());
      expect(result.errorOrNull?.code, code);
    }
    for (final after in [
      '',
      'x',
      "1.discount:1' OR 1=1",
      '99999999999999999.a:1',
    ]) {
      final result = await venue.boss.call(
        getActivityLog,
        ActivityLogRequest(after: after),
      );
      expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
    }
  });
}

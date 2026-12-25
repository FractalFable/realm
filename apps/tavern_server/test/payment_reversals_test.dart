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

    Future<List<PaidBillDto>> paid() async => (await venue.waiter.call(
      getPaidBills,
      const PaidBillsRequest(),
    )).valueOrNull!.bills;
    Future<ApiResult<void>> undo(int? id) =>
        venue.waiter.call(undoPayment, UndoPaymentRequest(id!));
    void expectRefused(ApiResult<void> result, Map<String, String> why) {
      expect(result.errorOrNull?.code, ApiErrorCode.conflict);
      expect(result.errorOrNull?.fieldErrors, why);
    }

    test('undoing a part payment makes it due again, once', () async {
      await pay(300);
      await pay(200, .card);
      final [cash, card] = (await bill()).payments;
      expect((cash.canUndo, card.canUndo), (true, true));
      final results = await Future.wait([undo(card.id), undo(card.id)]);
      expect(results.map((result) => result.isOk), [true, true]);
      final open = await bill();
      expect(open.due, _eur(700));
      expect(open.payments, [cash]);
    });

    test('an undone payment that arrives again does not count', () async {
      final request = RecordPaymentRequest(
        key: .random(),
        billId: (await bill()).id,
        method: .cash,
        amount: _eur(300),
      );
      Future<ApiResult<void>> send() =>
          venue.waiter.call(recordPayment, request);
      expect((await send()).isOk, isTrue);
      expect((await send()).isOk, isTrue);
      await undo((await bill()).payments.single.id);
      expectRefused(await send(), {'key': 'undone'});
      expect((await bill()).due, _eur(1000));
    });

    test('undoing the last payment opens the bill again', () async {
      await pay(400, .card);
      await pay(600);
      final closed = (await paid()).single;
      expect((closed.table.name, closed.total), ('1', _eur(1000)));
      final queued = await pool.execute('SELECT status FROM fiscal_receipts');
      expect(queued.single, ['queued']);

      expect((await undo(closed.payments.last.id)).isOk, isTrue);
      expect(await paid(), isEmpty);
      final open = await bill();
      expect((open.id, open.due), (closed.id, _eur(600)));
      expect(await pool.execute('SELECT 1 FROM fiscal_receipts'), isEmpty);
      // The till never heard of it.
      expect(await pool.execute('SELECT 1 FROM fiscal_corrections'), isEmpty);

      await pay(600, .card);
      final sale = await FiscalQueueRepository(pool).sale(closed.id);
      expect(sale.sale!.payments, [(methodId: '2', amount: 1000)]);
      expect((await paid()).single.payments, hasLength(2));
    });

    test('a receipt in the till has to be cancelled there', () async {
      await pay(1000);
      final payment = (await paid()).single.payments.single;
      for (final changes in [
        "status = 'sending'",
        "status = 'stopped', problem = 'unclear'",
        "status = 'created', till_id = 'sale-1'",
      ]) {
        await pool.execute('UPDATE fiscal_receipts SET $changes');
        expectRefused(await undo(payment.id), {'receipt': 'pending'});
        expect(await paid(), hasLength(1));
      }
      await pool.execute(
        "UPDATE fiscal_receipts SET status = 'issued', issuer_code = 'zoi', "
        "office_code = 'eor', finished_at = '2026-06-11', "
        "accepted_at = '2026-06-10'",
      );
      expect((await undo(payment.id)).isOk, isTrue);
      expect(
        (await pool.execute(
          'SELECT kind, amount_minor_units, till_id, issuer_code, office_code, '
          'done_at FROM fiscal_corrections',
        )).single,
        ['undo', 1000, 'sale-1', 'zoi', 'eor', null],
      );
      const dated = "SELECT accepted_at = '2026-06-10' FROM fiscal_corrections";
      expect((await pool.execute(dated)).single, [true]);
      final list = await venue.waiter.call(getFiscalReceipts, _none);
      final todo = list.valueOrNull!.corrections.single;
      expect((todo.kind, todo.amount), (FiscalCorrectionKind.undo, _eur(1000)));
      expect((todo.tableName, todo.officeCode), ('1', 'eor'));
      // The next payment gets a receipt of its own.
      await pay(1000, .card);
      final next = await pool.execute(
        'SELECT status, till_id FROM fiscal_receipts',
      );
      expect(next.single, ['queued', null]);

      final request = FinishFiscalCorrectionRequest(todo.id);
      final guest = await venue.guest.call(finishFiscalCorrection, request);
      expect(guest.errorOrNull?.code, ApiErrorCode.unauthorized);
      for (final who in [venue.waiter, venue.boss]) {
        final done = await who.call(finishFiscalCorrection, request);
        expect(done.isOk, isTrue);
      }
      final after = await venue.waiter.call(getFiscalReceipts, _none);
      expect(after.valueOrNull!.corrections, isEmpty);
      final doneBy = await pool.execute(
        'SELECT email FROM fiscal_corrections JOIN accounts a ON a.id = done_by',
      );
      expect(doneBy.single, ['ana@example.com']);
      final unknown = await venue.waiter.call(
        finishFiscalCorrection,
        const FinishFiscalCorrectionRequest(999),
      );
      expect(unknown.errorOrNull?.code, ApiErrorCode.notFound);
    });

    test('a correction never names the receipt that is right', () async {
      Future<List<(FiscalCorrectionKind, String?)>> codes() async {
        final list = await venue.waiter.call(getFiscalReceipts, _none);
        return [
          for (final c in list.valueOrNull!.corrections) (c.kind, c.officeCode),
        ];
      }

      await pay(1000);
      await pool.execute(
        "UPDATE fiscal_receipts SET status = 'byHand', finished_at = now()",
      );
      await undo((await paid()).single.payments.single.id);
      const dated = 'SELECT accepted_at IS NOT NULL FROM fiscal_corrections';
      expect((await pool.execute(dated)).single, [true]);
      await pay(1000);
      await pool.executeAll('''
UPDATE fiscal_receipts SET status = 'issued', till_id = 'sale-2',
  issuer_code = 'zoi-2', office_code = 'eor-2', finished_at = now();
INSERT INTO fiscal_corrections (bill_id, kind, amount_minor_units)
  SELECT bill_id, 'refund', 100 FROM fiscal_receipts;''');
      expect(await codes(), [
        (FiscalCorrectionKind.undo, null),
        (FiscalCorrectionKind.refund, 'eor-2'),
      ]);
    });

    Future<ApiResult<void>> refund(
      int? id,
      int amount, {
      PaymentMethod method = .cash,
      PaymentKey? key,
      String reason = 'Cold',
      String currency = 'EUR',
    }) => venue.waiter.call(
      refundPayment,
      RefundPaymentRequest(
        key: key ?? .random(),
        paymentId: id!,
        method: method,
        amount: Money(minorUnits: amount, currencyCode: currency),
        reason: reason,
      ),
    );

    test('a paid bill can give money back, and stays paid', () async {
      await pay(400, .card);
      await pay(600);
      final [card, cash] = (await paid()).single.payments;
      final key = PaymentKey.random();
      // The first answer got lost, and somebody taps again.
      final results = await Future.wait([
        for (var i = 0; i < 3; i++)
          refund(card.id, 150, method: .card, key: key),
      ]);
      expect(results.map((result) => result.isOk), [true, true, true]);
      expectRefused(await refund(card.id, 150, key: key), {'key': 'taken'});
      expectRefused(
        await refund(card.id, 150, method: .card, key: key, reason: 'Late'),
        {'key': 'taken'},
      );
      expect((await refund(card.id, 250)).isOk, isTrue);
      expect((await refund(cash.id, 100)).isOk, isTrue);

      final after = (await paid()).single;
      expect(after.total, _eur(1000));
      expect(
        [for (final p in after.payments) (p.refunded, p.left, p.canUndo)],
        [(_eur(400), _eur(0), false), (_eur(100), _eur(500), false)],
      );
      expectRefused(await undo(cash.id), {'payment': 'refunded'});

      final rows = await pool.execute('''
SELECT method, amount_minor_units, reason, email
FROM payment_events JOIN accounts a ON a.id = account_id
WHERE kind = 'refund' ORDER BY payment_events.id''');
      expect(rows, [
        ['card', -150, 'Cold', 'ana@example.com'],
        ['cash', -250, 'Cold', 'ana@example.com'],
        ['cash', -100, 'Cold', 'ana@example.com'],
      ]);
      final own = (await venue.waiter.call(
        getOpenTakings,
        _none,
      )).valueOrNull!.own!;
      expect((own.cash, own.card), (_eur(250), _eur(250)));
      // One for each time, because the bill has a receipt.
      final receipts = await venue.waiter.call(getFiscalReceipts, _none);
      expect(
        [for (final c in receipts.valueOrNull!.corrections) (c.kind, c.amount)],
        [
          for (final amount in [150, 250, 100])
            (FiscalCorrectionKind.refund, _eur(amount)),
        ],
      );
    });

    test('an order can be cancelled once the money is back', () async {
      // Besides the two beers for 10.00: one that is kept, and one that is
      // cancelled before anybody pays.
      await pool.executeAll('''
INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, '1', sha256(n::text::bytea) FROM bills, generate_series(2, 3) n;
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
  SELECT o.id, 0, 'beer', '{"en": "Beer"}', 1, 300 FROM orders o
  WHERE NOT EXISTS (SELECT FROM order_lines WHERE order_id = o.id);''');
      final [order, kept, early] = (await bill()).orders;
      Future<ApiResult<EmptyPayload>> cancel([OrderDto? other]) =>
          venue.waiter.call(
            setOrderStatus,
            SetOrderStatusRequest((other ?? order).id, status: .cancelled),
          );
      expect((await cancel(early)).isOk, isTrue);
      await pay(400, .card);
      await pay(900);
      final PaidBillDto(id: billId, payments: [card, cash]) =
          (await paid()).single;
      expectRefused(await cancel(), {'payments': 'paid'});
      await refund(card.id, 400);
      await refund(cash.id, 599);
      expectRefused(await cancel(), {'payments': 'paid'}); // One cent is left.
      await refund(cash.id, 1);
      expect((await cancel()).isOk, isTrue);

      final open = await venue.waiter.call(getOpenOrders, _none);
      expect([for (final o in open.valueOrNull!.orders) o.id], [kept.id]);
      expectRefused(await cancel(kept), {'payments': 'paid'});
      final stays = (await paid()).single;
      expect((stays.id, stays.total), (billId, _eur(1300)));
      // The till gets the sale as guests paid it, and staff correct it there.
      final sale = (await FiscalQueueRepository(pool).sale(billId)).sale!;
      expect(sale.total, 1300);
    });

    test('without a receipt there is none to correct', () async {
      await pool.execute('UPDATE fiscal_settings SET is_on = false');
      await pay(1000);
      final payment = (await paid()).single.payments.single;
      expect((await refund(payment.id, 1000)).isOk, isTrue);
      expect(await pool.execute('SELECT 1 FROM fiscal_corrections'), isEmpty);
    });

    test('gives back what was paid online', () async {
      await pool.execute('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units)
  SELECT repeat('o', 22), id, 'online', 300 FROM bills''');
      await pay(700);
      final online = (await paid()).single.payments.first;
      expectRefused(await refund(online.id, 100, method: .card), {
        'method': 'other',
      });
      expect((await refund(online.id, 100, method: .online)).isOk, isTrue);
      expect((await refund(online.id, 200)).isOk, isTrue);
      expect((await paid()).single.payments.first.left, _eur(0));
    });

    test('refuses a refund that does not fit', () async {
      await pay(400);
      final undone = (await bill()).payments.single;
      await undo(undone.id);
      await pay(300, .card);
      final part = (await bill()).payments.single;
      // The bill can still change, so there is nothing to give back yet.
      expectRefused(await refund(part.id, 100), {'bill': 'open'});
      await pay(700);
      final cash = (await paid()).single.payments.last;
      expectRefused(await refund(cash.id, 1, method: .card), {
        'method': 'other',
      });
      expectRefused(await refund(cash.id, 701), {'amount': 'left'});
      expectRefused(await refund(cash.id, 1, currency: 'USD'), {
        'amount': 'left',
      });
      expect((await refund(cash.id, 500)).isOk, isTrue);
      expectRefused(await refund(cash.id, 201), {'amount': 'left'});
      // Together they would be too much.
      final both = await Future.wait([
        refund(cash.id, 150),
        refund(cash.id, 150),
      ]);
      expect(both.where((result) => result.isOk), hasLength(1));

      final refundId =
          (await pool.execute(
                "SELECT min(id) FROM payment_events WHERE kind = 'refund'",
              )).single.single!
              as int;
      for (final id in [undone.id, refundId, 999999]) {
        final result = await refund(id, 1);
        expect(result.errorOrNull?.code, ApiErrorCode.notFound);
        expect(result.errorOrNull?.fieldErrors, {'payment': 'unknown'});
      }
      final guest = await venue.guest.call(
        refundPayment,
        RefundPaymentRequest(
          key: .random(),
          paymentId: cash.id!,
          method: .cash,
          amount: _eur(1),
          reason: 'Cold',
        ),
      );
      expect(guest.errorOrNull?.code, ApiErrorCode.unauthorized);
    });

    test('a worker that has the receipt finds it gone', () async {
      await pay(1000);
      final queue = FiscalQueueRepository(pool);
      final claim = (await queue.claim())!;
      await undo((await paid()).single.payments.single.id);
      expect(await queue.startSending(claim), isNull);
      await pay(1000);
      expect(await queue.startSending(claim), isNull);
      expect((await queue.claim())!.attempts, 1);
    });

    test('money that has moved or was counted cannot be undone', () async {
      await pay(300);
      final counted = (await bill()).payments.single;
      final takings = await venue.waiter.call(getOpenTakings, _none);
      final own = takings.valueOrNull!.own!;
      final report = await venue.waiter.call(
        saveCashReport,
        SaveCashReportRequest(
          scope: .own,
          lastPaymentId: own.lastPaymentId,
          payments: own.payments,
          cash: own.cash,
          card: own.card,
          openingFloat: _eur(0),
          counted: _eur(300),
          note: null,
        ),
      );
      expect(report.isOk, isTrue);
      expect((await bill()).payments.single.canUndo, isFalse);
      expectRefused(await undo(counted.id), {'payment': 'counted'});

      await pay(200);
      await reverse('refund', 50);
      expectRefused(await undo((await bill()).payments.last.id), {
        'payment': 'refunded',
      });

      await pool.execute('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units)
  SELECT repeat('o', 22), id, 'online', 100 FROM bills''');
      final online = (await bill()).payments.last;
      expect((online.method, online.canUndo), (PaymentMethod.online, false));
      expectRefused(await undo(online.id), {'payment': 'online'});
      expect((await bill()).due, _eur(400));

      expect((await undo(999999)).errorOrNull?.code, ApiErrorCode.notFound);
      // Not a payment, but the refund.
      expect(
        (await undo(online.id! - 1)).errorOrNull?.code,
        ApiErrorCode.notFound,
      );
      final guest = await venue.guest.call(
        undoPayment,
        UndoPaymentRequest(counted.id!),
      );
      expect(guest.errorOrNull?.code, ApiErrorCode.unauthorized);
    });

    test('a bill does not open where others sit, or without a table', () async {
      await pay(1000);
      final closed = (await paid()).single;
      final payment = closed.payments.single;
      await pool.execute('''
INSERT INTO bills (table_id, currency_code)
  SELECT id, 'EUR' FROM venue_tables WHERE name = '1' ''');
      expectRefused(await undo(payment.id), {'table': 'taken'});
      await pool.execute('DELETE FROM bills WHERE closed_at IS NULL');
      await pool.execute("DELETE FROM venue_tables WHERE name = '1'");
      expectRefused(await undo(payment.id), {'table': 'gone'});
      expect(await paid(), [closed]);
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
          // The receipt was corrected for this bill as it is.
          (PaymentMethod.cash, _eur(700), false),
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
  SELECT repeat('b', 22), id, 'online', 700 FROM bills;
INSERT INTO fiscal_receipts (bill_id) SELECT id FROM bills;''');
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
    final receipts = await pool.execute(
      'SELECT status, accepted_at FROM fiscal_receipts',
    );
    expect(receipts.single, ['queued', null]);
  });
}

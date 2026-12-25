import 'dart:async';

import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

/// A till that does what the test says.
class _FakeTill implements PosFiscalProvider {
  final List<FiscalSale> sales = [];
  int confirmations = 0;
  FutureOr<String> Function() onSale = () => 'sale-1';
  void Function() onConfirm = () {};
  FiscalCodes? codes = (issuer: 'zoi', office: 'eor');

  @override
  Future<String> createSale(FiscalSale sale) async {
    sales.add(sale);
    return await onSale();
  }

  @override
  Future<FiscalCodes?> codesOf(String tillId) async => codes;

  @override
  Future<void> confirm(String tillId) async {
    confirmations++;
    onConfirm();
  }

  @override
  Future<List<TillEntry>> articles() async => const [];

  @override
  Future<List<TillEntry>> paymentMethods() async => const [];
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late Pool<void> pool;
  late _FakeTill till;
  late FiscalQueueRepository queue;
  late FiscalWorker worker;
  late int changes;
  setUp(() async {
    final venue = await openVenue(postgres);
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    till = _FakeTill();
    changes = 0;
    queue = FiscalQueueRepository(pool);
    worker = FiscalWorker(
      queue,
      till: () async => till,
      onChanged: () => changes++,
    );
    // A paid bill: two beers in two orders, a soup, free water, and a
    // cancelled soup.
    await pool.executeAll('''
UPDATE fiscal_settings SET cash_method_id = '1', card_method_id = '2', is_on = true;
INSERT INTO fiscal_articles VALUES ('beer', '42'), ('soup', '7');
INSERT INTO bills (currency_code, closed_at) VALUES ('EUR', now());
INSERT INTO orders (bill_id, table_name, table_zone, token_hash, status)
  SELECT id, '4', 'Terrace', sha256(n::text::bytea), s FROM bills,
    (VALUES (1, 'served'), (2, 'served'), (3, 'cancelled')) o(n, s) ORDER BY n;
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
  SELECT id, position, item, '{"en": "Thing"}', 1, price
  FROM (SELECT id, row_number() OVER (ORDER BY number) n FROM orders) o
  JOIN (VALUES (1, 0, 'beer', 335), (1, 1, 'water', 0), (2, 0, 'soup', 500),
    (2, 1, 'beer', 335), (3, 0, 'soup', 500)) l(n, position, item, price)
  USING (n);
INSERT INTO payment_events (key, bill_id, method, amount_minor_units, account_id)
  SELECT repeat(k, 22), b.id, method, amount,
    (SELECT id FROM accounts WHERE email = 'ana@example.com')
  FROM bills b, (VALUES ('a', 'cash', 500), ('b', 'card', 600),
    ('c', 'cash', 70)) p(k, method, amount);
INSERT INTO fiscal_receipts (bill_id) SELECT id FROM bills;''');
  });

  Future<List<Object?>> state() async => (await pool.execute(
    'SELECT status, problem, problem_detail FROM fiscal_receipts',
  )).single;

  /// Lets the time pass that the worker waits.
  Future<void> wait() =>
      pool.execute('UPDATE fiscal_receipts SET next_attempt_at = now()');

  test('sends a closed bill once, and keeps its tax codes', () async {
    await worker.runOnce();
    await worker.runOnce();
    final sale = till.sales.single;
    expect(sale.name, 'Terrace 4');
    expect(sale.reference, matches(r'^Tavern [0-9a-f]{8}$'));
    expect(sale.currencyCode, 'EUR');
    expect(sale.lines, [
      (articleId: '42', quantity: 2, unitPrice: 335),
      (articleId: '7', quantity: 1, unitPrice: 500),
    ]);
    expect(sale.payments, [
      (methodId: '2', amount: 600),
      (methodId: '1', amount: 570),
    ]);
    expect(till.confirmations, 0, reason: 'It had the codes already.');
    final rows = await pool.execute(
      'SELECT status, till_id, issuer_code, office_code, '
      'finished_at IS NOT NULL FROM fiscal_receipts',
    );
    expect(rows.single, ['issued', 'sale-1', 'zoi', 'eor', true]);
    final accepted = await pool.execute(
      'SELECT accepted_at BETWEEN queued_at AND finished_at '
      'FROM fiscal_receipts',
    );
    expect(accepted.single, [true]);
    expect(changes, 2);
  });

  test('sends again only what the till did not take', () async {
    for (final (error, problem) in const [
      (FiscalUnavailable('Busy'), 'unavailable'),
      (FiscalAccessDenied(), 'credentials'),
    ]) {
      till
        ..sales.clear()
        ..onSale = () => throw error;
      await worker.runOnce();
      expect(await state(), ['queued', problem, error.detail]);
      await worker.runOnce();
      expect(till.sales, hasLength(1), reason: 'Not before its time.');
      await wait();
    }
    till.onSale = () => 'sale-1';
    await worker.runOnce();
    expect(await state(), ['issued', null, null]);
  });

  test('waits for staff when the till says no or nobody knows', () async {
    for (final (error, problem) in const [
      (FiscalUnclear('HTTP 500'), 'unclear'),
      (FiscalRefused('Article 7 is disabled.'), 'refused'),
    ]) {
      await pool.execute("UPDATE fiscal_receipts SET status = 'queued'");
      till
        ..sales.clear()
        ..onSale = () => throw error;
      await worker.runOnce();
      await wait();
      await worker.runOnce();
      expect(till.sales, hasLength(1));
      expect(await state(), ['stopped', problem, error.detail]);
    }
  });

  test('a worker that dies while sending leaves it to staff', () async {
    final claim = (await queue.claim())!;
    expect(await queue.startSending(claim), isNotNull);
    await worker.runOnce();
    expect(await state(), [
      'sending',
      null,
      null,
    ], reason: 'It may still work.');
    await wait();
    await worker.runOnce();
    expect(await state(), ['stopped', 'unclear', null]);
    expect(till.sales, isEmpty);
  });

  test('an answer that comes late still counts, until staff act', () async {
    final sending = (await queue.startSending((await queue.claim())!))!;
    await pool.execute(
      "UPDATE fiscal_receipts SET status = 'stopped', problem = 'unclear'",
    );
    expect(await queue.created(sending, 'late'), isTrue);
    expect(await queue.created(sending, 'late'), isTrue);
    expect(await state(), ['created', null, null]);

    // Staff had it sent again, and another worker is at it.
    await pool.execute(
      "UPDATE fiscal_receipts SET status = 'queued', till_id = NULL, "
      'next_attempt_at = now()',
    );
    await queue.startSending((await queue.claim())!);
    await queue.postpone(sending, delay: .zero, problem: .unavailable);
    await queue.stop(sending, .refused, null);
    expect(await queue.created(sending, 'late'), isFalse);
    expect(await state(), ['sending', null, null]);
  });

  test("does not lose the till's id when the database is away", () async {
    final errors = <Object>[];
    till.onSale = () async {
      await pool.execute('ALTER TABLE fiscal_receipts RENAME TO away');
      return 'sale-1';
    };
    final patient = FiscalWorker(
      queue,
      till: () async => till,
      pause: const Duration(milliseconds: 50),
      onError: (error) {
        errors.add(error);
        if (errors.length == 2) {
          unawaited(pool.execute('ALTER TABLE away RENAME TO fiscal_receipts'));
        }
      },
    );
    await patient.runOnce();
    expect(errors, isNotEmpty);
    expect(errors, everyElement(isA<ServerException>()));
    expect(await state(), ['issued', null, null]);
  });

  test('says so if the ways to pay are not set up', () async {
    await pool.execute(
      'UPDATE fiscal_settings SET is_on = false, cash_method_id = NULL',
    );
    await worker.runOnce();
    expect(await state(), [
      'stopped',
      'credentials',
      'The ways to pay are not set up.',
    ]);
  });

  test('two workers never send the same bill', () async {
    final other = FiscalWorker(queue, till: () async => till);
    await Future.wait([worker.runOnce(), other.runOnce()]);
    expect(till.sales, hasLength(1));
  });

  test('asks for the confirmation until it is there', () async {
    till
      ..codes = null
      ..onConfirm = () => throw const FiscalRefused('No certificate');
    for (var i = 1; i <= 3; i++) {
      await worker.runOnce();
      expect(till.confirmations, i);
      expect(
        await state(),
        i < 3
            ? ['created', null, null]
            : ['created', 'unconfirmed', 'No certificate'],
      );
      await wait();
    }
    till.codes = (issuer: 'zoi', office: 'eor');
    await worker.runOnce();
    expect(await state(), ['issued', null, null]);
    expect(till.sales, hasLength(1));
  });

  test('says what is missing before the till hears of the bill', () async {
    await pool.execute("DELETE FROM fiscal_articles WHERE item_id = 'soup'");
    await worker.runOnce();
    expect(await state(), ['stopped', 'articles', 'soup']);

    await pool.executeAll(
      '''
INSERT INTO fiscal_articles VALUES ('soup', '7');
UPDATE fiscal_receipts SET status = 'queued', next_attempt_at = now();
INSERT INTO payment_events (key, bill_id, method, amount_minor_units, account_id)
  SELECT repeat('d', 22), bill_id, 'cash', 1, account_id FROM payment_events LIMIT 1;''',
    );
    await worker.runOnce();
    expect(await state(), [
      'stopped',
      'refused',
      'The payments do not add up to the price.',
    ]);
    expect(till.sales, isEmpty);
  });

  test('without a key, bills wait', () async {
    final keyless = FiscalWorker(queue, till: () async => null);
    await keyless.runOnce();
    expect(await state(), ['queued', 'credentials', null]);
  });

  test('works on its own until it is stopped, whatever goes wrong', () async {
    final errors = <Object>[];
    var isBroken = true;
    final busy = FiscalWorker(
      queue,
      till: () async => isBroken ? throw StateError('broken') : till,
      onError: errors.add,
      pause: const Duration(milliseconds: 20),
    )..start();
    Future<void> until(bool Function() isDone) async {
      while (!isDone()) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    await until(() => errors.isNotEmpty);
    expect(errors.single, isStateError);
    isBroken = false;
    final asked = Completer<void>();
    final answer = Completer<String>();
    till.onSale = () {
      asked.complete();
      return answer.future;
    };
    await wait();
    await asked.future;
    final stopped = busy.stop();
    answer.complete('late');
    await stopped;
    final rows = await pool.execute(
      'SELECT status, till_id FROM fiscal_receipts',
    );
    expect(rows.single, ['created', 'late'], reason: 'No answer gets lost.');
  });

  test('waits longer after each try', () {
    expect(
      [
        for (final n in [1, 2, 8, 9, 500]) FiscalWorker.delayAfter(n),
      ],
      [
        const Duration(seconds: 10),
        const Duration(seconds: 20),
        const Duration(seconds: 1280),
        const Duration(minutes: 30),
        const Duration(minutes: 30),
      ],
    );
  });
}

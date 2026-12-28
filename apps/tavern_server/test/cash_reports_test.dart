import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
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
  });

  /// Puts a bill with something to pay into the database.
  Future<String> bill(int amount, {String currency = 'EUR'}) async {
    final rows = await pool.execute(
      Sql.named('''
WITH t AS (
  INSERT INTO venue_tables (name, code)
  SELECT n, 'code-number-' || n FROM (SELECT gen_random_uuid()::text n) x
  RETURNING id, name
), b AS (
  INSERT INTO bills (table_id, currency_code)
  SELECT id, @currency FROM t RETURNING id
), o AS (
  INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT b.id, t.name, sha256(t.name::text::bytea) FROM b, t RETURNING id
), l AS (
  INSERT INTO order_lines
  SELECT id, 0, 'beer', '{"en": "Beer"}', 1, @amount:int8 FROM o
)
SELECT id::text FROM b'''),
      parameters: {'currency': currency, 'amount': amount},
    );
    return rows.single.single! as String;
  }

  Future<void> take(
    Browser who,
    int amount, {
    PaymentMethod method = .cash,
    String currency = 'EUR',
  }) async {
    final result = await who.call(
      recordPayment,
      RecordPaymentRequest(
        key: .random(),
        billId: await bill(amount, currency: currency),
        method: method,
        amount: Money(minorUnits: amount, currencyCode: currency),
      ),
    );
    expect(result.isOk, isTrue);
  }

  Future<OpenTakingsDto> open(Browser who) async =>
      (await who.call(getOpenTakings, _none)).valueOrNull!;
  Future<CashReportsDto> list(Browser who, {int? before}) async =>
      (await who.call(
        getCashReports,
        CashReportsRequest(before: before),
      )).valueOrNull!;
  SaveCashReportRequest count(
    TakingsDto takings, {
    CashReportScope scope = .own,
    int float = 10000,
    int missing = 0,
    String? note,
  }) => SaveCashReportRequest(
    scope: scope,
    lastPaymentId: takings.lastPaymentId,
    payments: takings.payments,
    cash: takings.cash,
    card: takings.card,
    openingFloat: Money(minorUnits: float, currencyCode: takings.currencyCode),
    counted: Money(
      minorUnits: float + takings.cash.minorUnits - missing,
      currencyCode: takings.currencyCode,
    ),
    note: note,
  );
  void expectChanged(ApiResult<Object?> result) {
    expect(result.errorOrNull?.code, ApiErrorCode.conflict);
    expect(result.errorOrNull?.fieldErrors, {'payments': 'changed'});
  }

  test('a waiter counts what they took, once', () async {
    expect(
      await open(venue.waiter),
      const OpenTakingsDto(own: null, everyone: null),
    );
    await take(venue.waiter, 1200);
    await take(venue.waiter, 800, method: .card);
    await take(venue.waiter, 300);
    await take(venue.boss, 5000);

    final before = await open(venue.waiter);
    final own = before.own!;
    expect((own.cash, own.card, own.payments), (_eur(1500), _eur(800), 3));
    expect(own.people.single.displayName, 'Ana');
    expect(own.firstAt.isBefore(own.lastAt), isTrue);
    final all = before.everyone!;
    expect([for (final p in all.people) p.displayName], ['Ana', null]);
    expect((all.cash, all.card), (_eur(6500), _eur(800)));

    final result = await venue.waiter.call(
      saveCashReport,
      count(own, missing: 50, note: ' Paid for ice '),
    );
    final report = result.valueOrNull!;
    expect(report.takings, own);
    expect(report.displayName, 'Ana');
    expect(report.note, 'Paid for ice');
    expect(report.expected, _eur(11500));
    expect(report.difference, _eur(-50));

    final after = await open(venue.waiter);
    expect(after.own, isNull);
    expect(after.everyone!.cash, _eur(5000));
    expect(after.everyone!.people.single.displayName, isNull);
    expect((await list(venue.waiter)).reports, [report]);
  });

  test('money given back is off what that person took', () async {
    await take(venue.waiter, 1200);
    await take(venue.waiter, 800, method: .card);
    await take(venue.boss, 100);
    // The boss gives back what Ana took: a card payment, partly in cash.
    await pool.executeAll('''
INSERT INTO payment_events
  (key, bill_id, method, amount_minor_units, account_id, kind, payment_id, reason)
SELECT repeat(right(g.method, 1), 22), p.bill_id, g.method, -g.amount,
  boss.account_id, 'refund', p.id, 'Cold'
FROM payment_events p, (VALUES ('cash', 300), ('card', 50), ('online', 90)) g (method, amount),
  (SELECT account_id FROM payment_events ORDER BY id DESC LIMIT 1) boss
WHERE p.method = 'card';''');

    // What went back online never was in anybody's hands.
    final all = (await open(venue.waiter)).everyone!;
    final [ana, boss] = all.people;
    expect((ana.cash, ana.card, ana.payments), (_eur(1200), _eur(800), 2));
    expect((ana.cashBack, ana.cardBack), (_eur(0), _eur(0)));
    expect((boss.cash, boss.card, boss.payments), (_eur(-200), _eur(-50), 1));
    expect((boss.cashBack, boss.cardBack), (_eur(300), _eur(50)));

    final own = (await open(venue.boss)).own!;
    final result = await venue.boss.call(saveCashReport, count(own));
    final report = result.valueOrNull!;
    expect(report.takings, own);
    expect(report.expected, _eur(9800));
    expect((await open(venue.boss)).own, isNull);
    // Later there is nothing but money to give back.
    await pool.execute('''
INSERT INTO payment_events
  (key, bill_id, method, amount_minor_units, account_id, kind, payment_id, reason)
SELECT repeat('x', 22), bill_id, 'cash', -10, account_id, 'refund', id, 'Cold'
FROM payment_events WHERE kind = 'payment' ORDER BY id DESC LIMIT 1''');
    final late = (await open(venue.boss)).own!;
    expect((late.cash, late.payments), (_eur(-10), 0));
    expect((await venue.boss.call(saveCashReport, count(late))).isOk, isTrue);
  });

  test('sees a change that adds up to nothing', () async {
    await take(venue.waiter, 1000);
    await pool.execute('''
INSERT INTO payment_events
  (key, bill_id, method, amount_minor_units, account_id, kind, payment_id, reason)
SELECT repeat('x', 22), bill_id, 'cash', -1000, account_id, 'refund', id, 'Cold'
FROM payment_events''');
    await take(venue.boss, 500);
    final seen = (await open(venue.boss)).everyone!;
    expect((seen.cash, seen.payments), (_eur(500), 2));
    final anas = count((await open(venue.waiter)).own!);
    expect((await venue.waiter.call(saveCashReport, anas)).isOk, isTrue);
    expectChanged(
      await venue.boss.call(saveCashReport, count(seen, scope: .everyone)),
    );
    final now = (await open(venue.boss)).everyone!;
    expect((now.lastPaymentId, now.cash), (seen.lastPaymentId, seen.cash));
  });

  test('one report can cover the drawer that everyone shares', () async {
    await take(venue.waiter, 1200);
    await take(venue.boss, 700, method: .card);
    final all = (await open(venue.waiter)).everyone!;
    final result = await venue.waiter.call(
      saveCashReport,
      count(all, scope: .everyone),
    );
    expect(result.valueOrNull!.takings, all);
    for (final who in [venue.waiter, venue.boss]) {
      final left = await open(who);
      expect((left.own, left.everyone), (null, null));
    }
  });

  test('saves nothing if the payments have changed', () async {
    await take(venue.waiter, 500);
    final request = count((await open(venue.waiter)).own!);
    await take(venue.waiter, 200, method: .card);
    expectChanged(await venue.waiter.call(saveCashReport, request));
    expect((await list(venue.waiter)).reports, isEmpty);
  });

  test('a count that arrives again covers no newer payment', () async {
    await take(venue.waiter, 500);
    final request = count((await open(venue.waiter)).own!);
    expect((await venue.waiter.call(saveCashReport, request)).isOk, isTrue);
    expectChanged(await venue.waiter.call(saveCashReport, request));
    // The same amount again.
    await take(venue.waiter, 500);
    expectChanged(await venue.waiter.call(saveCashReport, request));
    expect((await open(venue.waiter)).own!.cash, _eur(500));
    expect((await list(venue.waiter)).reports, hasLength(1));
  });

  test('counts that arrive together cover each payment once', () async {
    await take(venue.waiter, 500);
    final takings = await open(venue.waiter);
    final results = await Future.wait([
      for (var i = 0; i < 3; i++) ...[
        venue.waiter.call(saveCashReport, count(takings.own!)),
        venue.boss.call(
          saveCashReport,
          count(takings.everyone!, scope: .everyone),
        ),
      ],
    ]);
    expect(results.where((result) => result.isOk), hasLength(1));
  });

  test('counts one currency after the other', () async {
    await take(venue.waiter, 900, currency: 'CHF');
    await take(venue.waiter, 500);
    final first = (await open(venue.waiter)).own!;
    expect((first.currencyCode, first.payments), ('CHF', 1));
    final saved = await venue.waiter.call(saveCashReport, count(first));
    expect(saved.valueOrNull!.counted.currencyCode, 'CHF');
    final second = (await open(venue.waiter)).own!;
    expect((second.cash, second.payments), (_eur(500), 1));
  });

  test('admins see all reports, and others only their own', () async {
    final ids = <int>[];
    for (final who in [venue.waiter, venue.boss, venue.waiter]) {
      await take(who, 100);
      final result = await who.call(
        saveCashReport,
        count((await open(who)).own!),
      );
      ids.add(result.valueOrNull!.id);
    }
    Iterable<int> seen(CashReportsDto page) => page.reports.map((r) => r.id);
    expect(seen(await list(venue.boss)), ids.reversed);
    expect(seen(await list(venue.waiter)), [ids[2], ids[0]]);
    expect(seen(await list(venue.waiter, before: ids[2])), [ids[0]]);
  });

  test('gives old reports in pages', () async {
    await pool.execute('''
WITH b AS (
  INSERT INTO bills (currency_code, closed_at)
  VALUES ('EUR', now()) RETURNING id
), p AS (
  INSERT INTO payment_events
    (key, bill_id, method, amount_minor_units, account_id)
  SELECT lpad(n::text, 22, '0'), b.id, 'cash', 100, a.id
  FROM b, accounts a, generate_series(1, 31) n
  WHERE email = 'ana@example.com' RETURNING id, account_id
), r AS (
  INSERT INTO cash_reports (account_id, scope, currency_code,
    opening_float_minor_units, counted_minor_units)
  SELECT account_id, 'own', 'EUR', 0, 100 FROM p RETURNING id
)
INSERT INTO cash_report_payments (payment_id, report_id)
SELECT p.id, r.id FROM (SELECT id, row_number() OVER () n FROM p) p
JOIN (SELECT id, row_number() OVER () n FROM r) r USING (n)''');
    final first = await list(venue.waiter);
    expect((first.reports.length, first.hasMore), (30, true));
    final rest = await list(venue.waiter, before: first.reports.last.id);
    expect((rest.reports.length, rest.hasMore), (1, false));

    // An export has no pages.
    final today = DateTime.now().toUtc();
    SalesStatisticsRequest day(int offset) => SalesStatisticsRequest([
      for (final i in [offset, offset + 1])
        today.add(Duration(days: i, hours: -12)),
    ]);
    final all = await venue.boss.call(getCashReportExport, day(0));
    expect(all.valueOrNull!.reports, [...first.reports, ...rest.reports]);
    expect(all.valueOrNull!.hasMore, isFalse);
    for (final other in [-1, 1]) {
      final none = await venue.boss.call(getCashReportExport, day(other));
      expect(none.valueOrNull!.reports, isEmpty);
    }
    for (final (who, code) in [
      (venue.waiter, ApiErrorCode.forbidden),
      (venue.guest, ApiErrorCode.unauthorized),
    ]) {
      final refused = await who.call(getCashReportExport, day(0));
      expect(refused.errorOrNull?.code, code);
    }
  });

  test('refuses guests, and a note that is not one short line', () async {
    await take(venue.waiter, 100);
    final own = (await open(venue.waiter)).own!;
    for (final result in [
      await venue.guest.call(getOpenTakings, _none),
      await venue.guest.call(getCashReports, const CashReportsRequest()),
      await venue.guest.call(saveCashReport, count(own)),
    ]) {
      expect(result.errorOrNull?.code, ApiErrorCode.unauthorized);
    }
    for (final note in ['', 'a\nb', 'a' * 201]) {
      final result = await venue.waiter.call(
        saveCashReport,
        count(own, note: note),
      );
      expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
      expect(result.errorOrNull?.fieldErrors, {'note': 'invalid'});
    }
  });

  test('reports cannot be changed or removed', () async {
    await take(venue.waiter, 100);
    final own = (await open(venue.waiter)).own!;
    await venue.waiter.call(saveCashReport, count(own));
    for (final (table, column) in [
      ('cash_reports', 'note'),
      ('cash_report_payments', 'report_id'),
    ]) {
      for (final sql in [
        'UPDATE $table SET $column = NULL',
        'DELETE FROM $table',
        'TRUNCATE $table CASCADE',
      ]) {
        await expectLater(
          pool.execute(sql),
          throwsA(
            isA<ServerException>().having(
              (e) => e.message,
              'message',
              contains('append-only'),
            ),
          ),
        );
      }
    }
  });
}

import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

SalesDto _sold(int amount, int receipts) =>
    SalesDto(amount: amount, orders: receipts);

TillDay _day({
  List<TillArticleSales> articles = const [],
  List<TillPayments> payments = const [],
  List<TillHour> hours = const [],
  String currency = 'EUR',
}) => TillDay(
  currencyCode: currency,
  articles: articles,
  payments: payments,
  hours: hours,
);

TillArticleSales _article(String id, int thousandths, int gross, [String? n]) =>
    (
      articleId: id,
      name: n ?? id,
      thousandths: thousandths,
      net: gross - 1,
      gross: gross,
    );

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late Pool<void> pool;
  late TillSalesRepository stored;
  setUp(() async {
    venue = await openVenue(postgres);
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    stored = TillSalesRepository(pool);
  });

  // June, so Slovenia is two hours ahead of UTC.
  final request = TillStatisticsRequest(
    firstDay: DateTime.utc(2026, 6, 10),
    lastDay: DateTime.utc(2026, 6, 12),
  );

  Future<TillStatisticsDto> load() async =>
      (await venue.boss.call(getTillStatistics, request)).valueOrNull!;

  /// A paid bill whose receipt is this far.
  Future<void> receipt(
    int amount,
    String status, {
    required String at,
    String? acceptedAt,
    String? doneAt,
    String currency = 'EUR',
    int refund = 0,
    bool wasUndoneOnce = false,
  }) => pool
      .execute(
        Sql.named('''
WITH bill AS (
  INSERT INTO bills (currency_code, opened_at, closed_at)
  VALUES (@currency, '2026-01-01', '2026-01-01') RETURNING id
), receipt AS (
  INSERT INTO fiscal_receipts (bill_id, status, problem, till_id, issuer_code,
    office_code, queued_at, finished_at, accepted_at)
  SELECT id, @status, CASE @status WHEN 'stopped' THEN 'refused' END, 'x', 'x',
    'x', @at::text::timestamptz,
    CASE WHEN @status IN ('issued', 'byHand') THEN @at::text::timestamptz END,
    @accepted::text::timestamptz
  FROM bill
), correction AS (
  INSERT INTO fiscal_corrections (bill_id, kind, amount_minor_units, done_at)
  SELECT id, 'refund', @refund::int8, @done::text::timestamptz
  FROM bill WHERE @refund::int8 > 0
)
SELECT id::text FROM bill'''),
        parameters: {
          'currency': currency,
          'status': status,
          'at': at,
          'accepted': acceptedAt,
          'refund': refund,
          'done': doneAt,
        },
      )
      .then((rows) async {
        Future<int> event(String kind, int amount, [int? of]) async =>
            (await pool.execute(
                  Sql.named('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units,
  account_id, kind, payment_id, reason)
SELECT left(translate(gen_random_uuid()::text, '-', ''), 22), @bill:uuid,
  'cash', @amount:int8, id, @kind, @of:int8,
  CASE @kind WHEN 'refund' THEN 'Cold' END
FROM accounts LIMIT 1 RETURNING id'''),
                  parameters: {
                    'bill': rows.single.single,
                    'amount': amount,
                    'kind': kind,
                    'of': of,
                  },
                )).single.single!
                as int;
        if (wasUndoneOnce) {
          await event('undo', -amount, await event('payment', amount));
        }
        final paid = await event('payment', amount);
        if (refund > 0) {
          await event('refund', -refund, paid);
        }
      });

  test('adds up what the till sold, with how much Tavern knows', () async {
    await stored.save(
      'till',
      DateTime.utc(2026, 6, 10),
      _day(
        articles: [
          _article('1', 2500, 950, 'Beer'),
          _article('2', 1000, 2000, 'Soup'),
        ],
        payments: [
          (methodId: '1', name: 'Cash', gross: 950),
          (methodId: '2', name: 'Card', gross: 2000),
        ],
        hours: [
          (hour: 0, receipts: 1, gross: 950),
          (hour: 18, receipts: 2, gross: 2000),
        ],
      ),
    );
    await stored.save(
      'till',
      DateTime.utc(2026, 6, 12),
      _day(
        articles: [_article('1', 4000, 1520, 'Lager')],
        payments: [(methodId: '1', name: 'Notes', gross: 1520)],
        hours: [(hour: 18, receipts: 3, gross: 1520)],
      ),
    );
    // The days around are not asked for.
    for (final day in [9, 13]) {
      await stored.save(
        'till',
        DateTime.utc(2026, 6, day),
        _day(articles: [_article('9', 1000, 9999)]),
      );
    }
    // In Slovenia, these are the first and the last moment of these days.
    await receipt(500, 'issued', at: '2026-06-09T22:00:00Z', refund: 100);
    await receipt(
      300,
      'byHand',
      at: '2026-06-12T21:59:59Z',
      wasUndoneOnce: true,
    );
    await receipt(200, 'created', at: '2026-06-12T10:00:00Z');
    // Just outside, on a day that was not read, and not in the till.
    await receipt(1, 'issued', at: '2026-06-09T21:59:59Z');
    await receipt(1, 'issued', at: '2026-06-12T22:00:00Z');
    await receipt(1, 'issued', at: '2026-06-11T10:00:00Z');
    await receipt(1, 'issued', at: '2026-06-10T10:00:00Z', currency: 'USD');
    for (final status in ['queued', 'sending', 'stopped']) {
      await receipt(1, status, at: '2026-06-10T10:00:00Z');
    }

    final statistics = await load();
    expect(statistics.readAt, isNotNull);
    final sales = statistics.currencies.single;
    expect(sales.currencyCode, 'EUR');
    expect(sales.days, [_sold(2950, 3), SalesDto.none, _sold(1520, 3)]);
    expect(sales.hours, hasLength(24));
    expect(sales.hours[0], _sold(950, 1));
    expect(sales.hours[18], _sold(3520, 5));
    expect(sales.articles, const [
      TillArticleSalesDto(
        articleId: '1',
        name: 'Lager',
        thousandths: 6500,
        amount: 2470,
      ),
      TillArticleSalesDto(
        articleId: '2',
        name: 'Soup',
        thousandths: 1000,
        amount: 2000,
      ),
    ]);
    expect(sales.payments, const [
      TillPaymentsDto(name: 'Notes', amount: 2470),
      TillPaymentsDto(name: 'Card', amount: 2000),
    ]);
    expect(sales.inTavern, _sold(1000, 3));
    // Tavern's own statistics stay without all of this.
    final own = await venue.boss.call(
      getSalesStatistics,
      SalesStatisticsRequest([
        for (var day = 10; day <= 13; day++) DateTime.utc(2026, 6, day, 3),
      ]),
    );
    expect(own.valueOrNull!.currencies, isEmpty);
  });

  test('counts what Tavern sent when the till got it', () async {
    for (final day in [10, 12]) {
      await stored.save(
        'till',
        DateTime.utc(2026, 6, day),
        _day(articles: [_article('1', 1000, 5000)]),
      );
    }
    Future<SalesDto> inTavern() async =>
        (await load()).currencies.single.inTavern;
    // Got it on a day in between, which was not read, or before.
    for (final at in ['2026-06-11T10:00:00Z', '2026-06-09T10:00:00Z']) {
      await receipt(1, 'issued', at: '2026-06-12T10:00:00Z', acceptedAt: at);
    }
    expect(await inTavern(), SalesDto.none);
    // Confirmed only days later, and the refund is even later.
    await receipt(
      700,
      'issued',
      at: '2026-06-20T10:00:00Z',
      acceptedAt: '2026-06-10T10:00:00Z',
      refund: 100,
      doneAt: '2026-06-20T10:00:00Z',
    );
    expect(await inTavern(), _sold(700, 1));
    await receipt(
      400,
      'issued',
      at: '2026-06-10T10:00:00Z',
      refund: 150,
      doneAt: '2026-06-12T10:00:00Z',
    );
    expect(await inTavern(), _sold(950, 2));

    // The till keeps a receipt until staff cancel it there.
    await pool.execute('''
INSERT INTO fiscal_corrections (bill_id, kind, amount_minor_units, accepted_at)
SELECT id, 'undo', 300, '2026-06-10T10:00:00Z' FROM bills LIMIT 1''');
    expect(await inTavern(), _sold(1250, 3));
    await pool.execute('''
UPDATE fiscal_corrections SET done_at = '2026-06-12T10:00:00Z'
WHERE kind = 'undo' ''');
    expect(await inTavern(), _sold(950, 3));
    // Nobody knows when the till got this one.
    await pool.execute('''
INSERT INTO fiscal_corrections (bill_id, kind, amount_minor_units, done_at)
SELECT id, 'undo', 20, '2026-06-12T10:00:00Z' FROM bills LIMIT 1''');
    expect(await inTavern(), _sold(950, 3));
  });

  test(
    'makes do with a part of the reports, and keeps currencies apart',
    () async {
      await stored.save(
        'till',
        DateTime.utc(2026, 6, 10),
        _day(
          currency: 'USD',
          payments: [(methodId: '1', name: 'Cash', gross: -100)],
        ),
      );
      await stored.save(
        'till',
        DateTime.utc(2026, 6, 11),
        _day(hours: [(hour: 7, receipts: 2, gross: 700)]),
      );
      await stored.save('till', DateTime.utc(2026, 6, 12), _day());
      final [euros, dollars] = (await load()).currencies;
      expect(euros.days, [SalesDto.none, _sold(700, 2), SalesDto.none]);
      expect(dollars.currencyCode, 'USD');
      expect(dollars.days, [_sold(-100, 0), SalesDto.none, SalesDto.none]);
      // Closed, or not ready: only the till could tell.
      expect((await load()).incompleteDays, [
        for (var day = 10; day <= 12; day++) DateTime.utc(2026, 6, day),
      ]);
    },
  );

  test('says which days are missing, and what is wrong', () async {
    await stored.save('till', DateTime.utc(2026, 6, 10), _day());
    Future<TillStatisticsDto> at(DateTime now, ServiceHealthDto till) =>
        TillStatisticsService(
          TillStatisticsRepository(pool),
          tillId: () async => till.isOn ? 'till' : null,
          health: () async => till,
          now: () => now,
        ).sales(request);
    final off = ServiceHealthDto(service: .till, isOn: false);
    final broken = ServiceHealthDto(
      service: .till,
      isOn: true,
      problem: .key,
      detail: 'No.',
    );
    final later = DateTime.utc(2026, 7);
    expect((await at(later, off)).unreadDays, isEmpty);
    final statistics = await at(later, broken);
    expect(statistics.isConnected, isTrue);
    expect(statistics.problem, ServiceProblem.key);
    expect(statistics.unreadDays, [
      DateTime.utc(2026, 6, 11),
      DateTime.utc(2026, 6, 12),
    ]);
    // The 12th is not over yet.
    expect((await at(DateTime.utc(2026, 6, 12, 9), broken)).unreadDays, [
      DateTime.utc(2026, 6, 11),
    ]);
  });

  test('days from an old till count once they are history', () async {
    for (final day in [10, 11]) {
      await stored.save(
        'old',
        DateTime.utc(2026, 6, day),
        _day(articles: [_article('1', 1000, day)]),
      );
    }
    Future<TillStatisticsDto> at(DateTime now, {String? tillId = 'new'}) =>
        TillStatisticsService(
          TillStatisticsRepository(pool),
          tillId: () async => tillId,
          health: () async =>
              ServiceHealthDto(service: .till, isOn: tillId != null),
          now: () => now,
        ).sales(request);
    // The worker reads the 31 days until the 11th of July from the new one.
    final statistics = await at(DateTime.utc(2026, 7, 12, 9));
    expect(statistics.currencies.single.days, [
      _sold(10, 0),
      SalesDto.none,
      SalesDto.none,
    ]);
    expect(statistics.unreadDays, [
      DateTime.utc(2026, 6, 11),
      DateTime.utc(2026, 6, 12),
    ]);
    final without = await at(DateTime.utc(2026, 7, 12, 9), tillId: null);
    expect(without.currencies.single.days.take(2), [
      _sold(10, 0),
      _sold(11, 0),
    ]);
  });

  test('a new venue has no till', () async {
    expect(await load(), TillStatisticsDto(isConnected: false));
  });

  test('only admins see it, and the days have to make sense', () async {
    for (final (browser, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      final result = await browser.call(getTillStatistics, request);
      expect(result.errorOrNull?.code, code);
    }
    final broken = Endpoint<Map<String, Object?>, TillStatisticsDto>.post(
      getTillStatistics.path,
      decodeRequest: (json) => json,
      encodeRequest: (json) => json,
      decodeResponse: TillStatisticsDto.fromJson,
      encodeResponse: (value) => value.toJson(),
    );
    final result = await venue.boss.call(broken, {
      'firstDay': '2026-06-02',
      'lastDay': '2026-06-01',
    });
    expect(result.errorOrNull?.code, ApiErrorCode.badRequest);
  });
}

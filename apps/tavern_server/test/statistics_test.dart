import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

/// Days from five in the morning. The clocks go back during the second one.
final _request = SalesStatisticsRequest([
  DateTime.utc(2030, 10, 25, 3),
  DateTime.utc(2030, 10, 26, 3),
  DateTime.utc(2030, 10, 27, 4),
  DateTime.utc(2030, 10, 28, 4),
]);

SalesDto _sold(int amount, [int orders = 1]) =>
    SalesDto(amount: amount, orders: orders);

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

  Future<String> bill([String currency = 'EUR']) async {
    final rows = await pool.execute(
      Sql.named('''
INSERT INTO bills (currency_code, opened_at, closed_at)
VALUES (@currency, '2030-01-01', '2030-01-01') RETURNING id::text'''),
      parameters: {'currency': currency},
    );
    return rows.single.first! as String;
  }

  Future<void> order(
    String billId,
    String at,
    Map<String, (int, int)> lines, {
    String status = 'served',
    String? name,
  }) async {
    final rows = await pool.execute(
      Sql.named('''
INSERT INTO orders (bill_id, table_name, token_hash, status, placed_at)
VALUES (@bill:uuid, '1', sha256(gen_random_uuid()::text::bytea), @status,
  @at::text::timestamptz)
RETURNING id::text'''),
      parameters: {'bill': billId, 'status': status, 'at': at},
    );
    for (final (position, MapEntry(:key, value: (quantity, price)))
        in lines.entries.indexed) {
      await pool.execute(
        Sql.named('''
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
VALUES (@order:uuid, @position:int4, @item, jsonb_build_object('en', @name::text),
  @quantity:int4, @price:int8)'''),
        parameters: {
          'order': rows.single.first,
          'position': position,
          'item': key,
          'name': name ?? key,
          'quantity': quantity,
          'price': price,
        },
      );
    }
  }

  Future<void> pay(String billId, String at, String method, int amount) =>
      pool.execute(
        Sql.named('''
INSERT INTO payment_events
  (key, bill_id, method, amount_minor_units, account_id, recorded_at)
SELECT left(translate(gen_random_uuid()::text, '-', ''), 22), @bill:uuid,
  @method, @amount:int8, id, @at::text::timestamptz
FROM accounts LIMIT 1'''),
        parameters: {
          'bill': billId,
          'method': method,
          'amount': amount,
          'at': at,
        },
      );

  /// Gives back some of the payment [of] that amount.
  Future<void> giveBack(
    String at,
    String method,
    int amount, {
    required int of,
  }) => pool.execute(
    Sql.named('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units,
  account_id, recorded_at, kind, payment_id, reason)
SELECT left(translate(gen_random_uuid()::text, '-', ''), 22), bill_id, @method,
  -@amount::int8, account_id, @at::text::timestamptz, 'refund', id, 'Cold'
FROM payment_events WHERE amount_minor_units = @of:int8'''),
    parameters: {'method': method, 'amount': amount, 'at': at, 'of': of},
  );

  Future<List<CurrencySalesDto>> load() async => (await venue.boss.call(
    getSalesStatistics,
    _request,
  )).valueOrNull!.currencies;

  Future<List<CurrencySalesExportDto>> exported() async =>
      (await venue.boss.call(getSalesExport, _request)).valueOrNull!.currencies;

  test('adds up days, hours, items and payments', () async {
    final first = await bill();
    // Just before the first day, and just as the last one is over.
    await order(first, '2030-10-25T02:59:59Z', {'beer': (9, 380)});
    await order(first, '2030-10-28T04:00:00Z', {'beer': (9, 380)});
    await order(first, '2030-10-25T03:00:00Z', {
      'beer': (2, 380),
      'soup': (1, 500),
    });
    // Not paid yet, but sold. The menu has a new name and price since.
    await order(
      first,
      '2030-10-25T18:30:00Z',
      {'beer': (1, 400)},
      name: 'Lager',
      status: 'placed',
    );
    await order(first, '2030-10-25T18:40:00Z', {
      'soup': (5, 500),
    }, status: 'cancelled');
    // In the 25th hour of the second day.
    await order(first, '2030-10-27T03:30:00Z', {'water': (3, 0)});
    await order(first, '2030-10-27T04:00:00Z', {'soup': (1, 500)});
    await pay(first, '2030-10-25T02:59:59Z', 'cash', 1);
    await pay(first, '2030-10-25T20:00:00Z', 'cash', 1000);
    await pay(first, '2030-10-27T20:00:00Z', 'cash', 200);
    await pay(first, '2030-10-27T20:00:00Z', 'card', 700);
    // The first one is about a payment from before these days.
    await giveBack('2030-10-26T20:00:00Z', 'cash', 1, of: 1);
    await giveBack('2030-10-27T21:00:00Z', 'cash', 50, of: 700);
    await giveBack('2030-10-27T21:00:00Z', 'card', 30, of: 700);
    await giveBack('2030-10-28T04:00:00Z', 'card', 20, of: 700);

    final sales = (await load()).single;
    expect(sales.currencyCode, 'EUR');
    expect(sales.days, [_sold(1660, 2), _sold(0), _sold(500)]);
    expect(sales.hours, hasLength(24));
    expect(sales.hours[0], _sold(1760, 2));
    expect(sales.hours[15], _sold(400));
    expect(sales.hours[23], _sold(0));
    expect(sales.hours.fold(SalesDto.none, (a, b) => a + b), _sold(2160, 4));
    expect(
      [
        for (final item in sales.items)
          (
            item.itemId,
            item.name.translations['en'],
            item.quantity,
            item.amount,
          ),
      ],
      [
        ('beer', 'Lager', 3, 1160),
        ('soup', 'soup', 2, 1000),
        ('water', 'water', 3, 0),
      ],
    );
    expect(sales.payments, {PaymentMethod.cash: 1200, PaymentMethod.card: 700});
    expect(sales.refunds, {PaymentMethod.cash: 51, PaymentMethod.card: 30});

    // The export says the same, day by day.
    final export = (await exported()).single;
    expect(export.currencyCode, 'EUR');
    expect(export.days, [
      DaySalesDto(
        sales: _sold(1660, 2),
        payments: const {.cash: 1000},
        refunds: const {},
      ),
      DaySalesDto(
        sales: _sold(0),
        payments: const {},
        refunds: const {.cash: 1},
      ),
      DaySalesDto(
        sales: _sold(500),
        payments: const {.cash: 200, .card: 700},
        refunds: const {.cash: 50, .card: 30},
      ),
    ]);
    expect(export.items, sales.items);
  });

  test('an undone payment is in neither, and a discount in both', () async {
    final id = await bill();
    await order(id, '2030-10-25T18:00:00Z', {'beer': (2, 380)});
    await pay(id, '2030-10-25T19:00:00Z', 'cash', 760);
    await pool.execute('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units,
  account_id, recorded_at, kind, payment_id)
SELECT repeat('u', 22), bill_id, method, -amount_minor_units, account_id,
  '2030-10-26T19:00:00Z', 'undo', id FROM payment_events''');
    await pool.execute('''
UPDATE order_lines SET percent_off = 50, ordered_price_minor_units = 380,
  unit_price_minor_units = 190''');
    final sales = (await load()).single;
    final export = (await exported()).single;
    expect(sales.days.first, _sold(380));
    expect(export.days.first.sales, _sold(380));
    expect(export.items.single.amount, 380);
    expect(sales.payments, isEmpty);
    for (final day in export.days) {
      expect((day.payments.length, day.refunds.length), (0, 0));
    }
  });

  test('keeps currencies apart, and lists only the best items', () async {
    await order(await bill('USD'), '2030-10-26T10:00:00Z', {
      for (var i = 1; i <= StatisticsRepository.maxItems + 5; i++)
        'item$i': (1, i),
    });
    await pay(await bill(), '2030-10-26T10:00:00Z', 'card', 5);
    final [euros, dollars] = await load();
    expect((euros.currencyCode, dollars.currencyCode), ('EUR', 'USD'));
    expect(euros.days, [SalesDto.none, SalesDto.none, SalesDto.none]);
    expect(euros.payments, {PaymentMethod.card: 5});
    expect(dollars.payments, isEmpty);
    expect(dollars.items, hasLength(StatisticsRepository.maxItems));
    expect(dollars.items.first.itemId, 'item25');

    final [exportedEuros, exportedDollars] = await exported();
    expect(exportedEuros.days[1].payments, {PaymentMethod.card: 5});
    expect(exportedEuros.items, isEmpty);
    expect(exportedDollars.days[1].payments, isEmpty);
    // An accountant needs every item.
    expect(exportedDollars.items, hasLength(StatisticsRepository.maxItems + 5));
    expect(
      exportedDollars.items.fold(0, (sum, item) => sum + item.amount),
      exportedDollars.days[1].sales.amount,
    );
  });

  test('a new venue has no statistics', () async {
    expect(await load(), isEmpty);
    expect(await exported(), isEmpty);
  });

  test('only admins see them, and the days have to make sense', () async {
    for (final (browser, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      final result = await browser.call(getSalesStatistics, _request);
      expect(result.errorOrNull?.code, code);
      final export = await browser.call(getSalesExport, _request);
      expect(export.errorOrNull?.code, code);
    }
    final broken = Endpoint<Map<String, Object?>, SalesStatisticsDto>.post(
      getSalesStatistics.path,
      decodeRequest: (json) => json,
      encodeRequest: (json) => json,
      decodeResponse: SalesStatisticsDto.fromJson,
      encodeResponse: (value) => value.toJson(),
    );
    final result = await venue.boss.call(broken, {
      'dayStarts': ['2030-10-25T03:00:00Z'],
    });
    expect(result.errorOrNull?.code, ApiErrorCode.badRequest);
  });
}

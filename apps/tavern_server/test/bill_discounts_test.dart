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
    // 17:00 in London, on a Monday.
    venue = await openVenue(
      postgres,
      clock: () => DateTime.utc(2029, 6, 18, 16),
    );
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    MenuItemDto item(String id, int price) => MenuItemDto(
      id: id,
      name: LocalizedText({'en': id}),
      price: _eur(price),
    );
    await venue.database.menu.replace(
      MenuDto(
        categories: [
          MenuCategoryDto(
            id: 'drinks',
            name: LocalizedText(const {'en': 'Drinks'}),
            items: [item('beer', 385), item('sweet', 1)],
          ),
          MenuCategoryDto(
            id: 'food',
            name: LocalizedText(const {'en': 'Food'}),
            items: [item('soup', 500)],
          ),
        ],
      ),
    );
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '1', zone: null),
    );
  });

  Future<OrderDto> order(Map<String, int> items, {required int total}) async {
    final tables = await venue.boss.call(getTables, _none);
    final result = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: tables.valueOrNull!.tables.single.code,
        token: .random(),
        items: [
          for (final MapEntry(:key, :value) in items.entries)
            OrderItemRequest(itemId: key, quantity: value),
        ],
        note: null,
        expectedTotal: _eur(total),
      ),
    );
    return result.valueOrNull!;
  }

  Future<List<BillDto>> bills() async =>
      (await venue.waiter.call(getOpenBills, _none)).valueOrNull!.bills;
  Future<BillDto> bill() async => (await bills()).single;
  Future<ApiResult<void>> discount(
    BillDto bill,
    int percentOff, {
    List<BillLine>? lines,
    Browser? by,
  }) => (by ?? venue.waiter).call(
    discountBill,
    DiscountBillRequest(
      billId: bill.id,
      lines:
          lines ??
          [
            for (final order in bill.orders)
              for (final line in order.lines)
                (orderId: order.id, position: line.position!),
          ],
      percentOff: percentOff,
      seenTotal: bill.total,
    ),
  );
  Future<ApiResult<void>> pay(BillDto bill, int amount) => venue.waiter.call(
    recordPayment,
    RecordPaymentRequest(
      key: .random(),
      billId: bill.id,
      method: .cash,
      amount: _eur(amount),
    ),
  );
  void expectRefused(ApiResult<void> result, Map<String, String> fields) {
    expect(result.errorOrNull?.code, ApiErrorCode.conflict);
    expect(result.errorOrNull?.fieldErrors, fields);
  }

  Future<List<List<Object?>>> given() async => [
    ...await pool.execute('''
SELECT position, percent_off, quantity, old_price_minor_units,
  new_price_minor_units, account_id IS NOT NULL
FROM order_discounts ORDER BY id'''),
  ];

  test('a whole bill costs less, and then as much as before', () async {
    await order({'beer': 2, 'soup': 1}, total: 1270);
    final before = await bill();
    expect((await discount(before, 10)).isOk, isTrue);
    final less = await bill();
    // 3.85 less 10 % is 3.465, so 3.47.
    expect((less.total, less.due), (_eur(2 * 347 + 450), _eur(1144)));
    final [beer, soup] = less.orders.single.lines;
    expect((beer.unitPrice, beer.fullPrice), (_eur(347), _eur(385)));
    expect((soup.percentOff, soup.fullPrice), (10, _eur(500)));
    // The app shows the same before it asks.
    expect(less.orders.single.lines, [
      for (final line in before.orders.single.lines) line.withPercentOff(10),
    ]);

    // Another one replaces it, and is off what it cost at first.
    expect((await discount(less, 20)).isOk, isTrue);
    expect((await bill()).total, _eur(2 * 308 + 400));
    expect((await discount(await bill(), 0)).isOk, isTrue);
    expect(await bill(), before);
    expect(await given(), [
      [0, 10, 2, 385, 347, true],
      [1, 10, 1, 500, 450, true],
      [0, 20, 2, 347, 308, true],
      [1, 20, 1, 450, 400, true],
      [0, 0, 2, 308, 385, true],
      [1, 0, 1, 400, 500, true],
    ]);
  });

  test('one item costs less, and nothing twice', () async {
    final placed = await order({'beer': 2, 'soup': 1}, total: 1270);
    final before = await bill();
    final beer = [(orderId: placed.id, position: 0)];
    // The answer got lost, or somebody tapped twice.
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) discount(before, 50, lines: beer),
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    expect((await bill()).total, _eur(2 * 193 + 500));
    expect(await given(), hasLength(1));

    // Somebody who still sees the bill from before changes nothing.
    expectRefused(await discount(before, 10), {'items': 'changed'});
    // What comes later costs the same as always.
    await order({'soup': 1}, total: 500);
    expect((await bill()).total, _eur(2 * 193 + 1000));
  });

  test('refuses what does not fit the bill', () async {
    final placed = await order({'beer': 1, 'soup': 1}, total: 885);
    final now = await bill();
    for (final line in [
      (orderId: placed.id, position: 7),
      (orderId: 'nope', position: 0),
      (orderId: now.id, position: 0),
    ]) {
      expectRefused(await discount(now, 10, lines: [line]), {
        'items': 'changed',
      });
    }
    final nobody = await discount(now, 10, by: venue.guest);
    expect(nobody.errorOrNull?.code, ApiErrorCode.unauthorized);
    for (final id in ['nope', placed.id]) {
      final result = await venue.waiter.call(
        discountBill,
        DiscountBillRequest(
          billId: id,
          lines: [(orderId: placed.id, position: 0)],
          percentOff: 10,
          seenTotal: now.total,
        ),
      );
      expect(result.errorOrNull?.code, ApiErrorCode.notFound);
    }

    await pay(now, 800);
    expectRefused(await discount(await bill(), 10), {'payments': 'paid'});
    expect((await bill()).total, _eur(885));
    expect(await given(), isEmpty);
    // Exactly what is paid settles it.
    final soup = [(orderId: placed.id, position: 1)];
    expect((await discount(await bill(), 17, lines: soup)).isOk, isTrue);
    expect(await bills(), isEmpty);
    expectRefused(await discount(now, 5), {'bill': 'closed'});
  });

  test('the till gets what the guest paid', () async {
    await pool.execute(
      "UPDATE fiscal_settings SET is_on = true, cash_method_id = '1', "
      "card_method_id = '2'",
    );
    await order({'beer': 2}, total: 770);
    await discount(await bill(), 50);
    final now = await bill();
    expect((await pay(now, 387)).errorOrNull?.fieldErrors, {'amount': 'due'});
    expect((await pay(now, 386)).isOk, isTrue);
    expect(await bills(), isEmpty);
    final receipts = await pool.execute('SELECT status FROM fiscal_receipts');
    expect(receipts.single.single, 'queued');
    final sales = await pool.execute(
      'SELECT sum(quantity * unit_price_minor_units)::int4 FROM order_lines',
    );
    expect(sales.single.single, 386);
  });

  test('a bill can be on the house', () async {
    final placed = await order({'beer': 1}, total: 385);
    await discount(await bill(), 100);
    expect((await bill()).total, _eur(0));
    for (final status in <OrderStatus>[.accepted, .ready, .served]) {
      await venue.waiter.call(
        setOrderStatus,
        SetOrderStatusRequest(placed.id, status: status),
      );
    }
    expect(await bills(), isEmpty);
  });

  test('a served bill on the house closes, and stays closed', () async {
    final placed = await order({'beer': 1}, total: 385);
    for (final status in <OrderStatus>[.accepted, .ready, .served]) {
      await venue.waiter.call(
        setOrderStatus,
        SetOrderStatusRequest(placed.id, status: status),
      );
    }
    final now = await bill();
    expect((await discount(now, 100)).isOk, isTrue);
    expect(await bills(), isEmpty);
    expectRefused(await discount(now, 0), {'bill': 'closed'});
    expect(await given(), [
      [0, 100, 1, 385, 0, true],
    ]);
  });

  test('it is off the price of a happy hour, or too small to see', () async {
    await venue.boss.call(
      saveHappyHour,
      HappyHourDto(
        id: null,
        days: const {.monday},
        hours: .parse(opens: '17:00', closes: '19:00'),
        percentOff: 20,
        categoryIds: const {'food'},
      ),
    );
    await order({'soup': 1, 'sweet': 1}, total: 401);
    final before = await bill();
    expect((await discount(before, 10)).isOk, isTrue);
    final [soup, sweet] = (await bill()).orders.single.lines;
    expect((soup.unitPrice, soup.fullPrice), (_eur(360), _eur(500)));
    expect((sweet.unitPrice, sweet.fullPrice), (_eur(1), null));
    final lines = before.orders.single.lines;
    expect([soup, sweet], [for (final line in lines) line.withPercentOff(10)]);
    expect((await discount(await bill(), 0)).isOk, isTrue);
    expect(await bill(), before);
  });

  test('what staff remove later goes for what it cost', () async {
    final placed = await order({'beer': 3}, total: 1155);
    await discount(await bill(), 50);
    await venue.waiter.call(
      removeOrderItem,
      RemoveOrderItemRequest(
        orderId: placed.id,
        position: 0,
        quantity: 1,
        seen: 3,
      ),
    );
    final now = await bill();
    expect(now.total, _eur(386));
    await discount(now, 0);
    expect((await bill()).total, _eur(770));
  });
}

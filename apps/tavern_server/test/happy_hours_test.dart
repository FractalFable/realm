import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late DateTime now;
  late bool isOn;
  late MenuCategoryDto category;
  late MenuItemDto item;
  late MenuItemDto elsewhere;

  /// In summer, 17:00 in London is 16:00 UTC. 18 June 2029 is a Monday.
  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime.utc(2029, 6, 17 + day, hour - 1, minute);
  Future<MenuDto> menu() async =>
      (await venue.guest.call(getMenu, _none)).valueOrNull!;
  Future<MenuItemDto> nowOf(MenuItemDto item) async => (await menu()).categories
      .expand((category) => category.items)
      .firstWhere((other) => other.id == item.id);

  setUp(() async {
    now = at(1, 16);
    isOn = true;
    venue = await openVenue(
      postgres,
      clock: () => now,
      isHappyHourOn: () => isOn,
    );
    final all = (await menu()).categories;
    bool isFit(MenuItemDto item) =>
        item.isAvailable && item.price.minorUnits > 100;
    category = all.firstWhere((category) => category.items.any(isFit));
    item = category.items.firstWhere(isFit);
    elsewhere = all
        .firstWhere((other) => other != category && other.items.any(isFit))
        .items
        .firstWhere(isFit);
  });

  HappyHourDto happyHour({
    String? id,
    int percentOff = 50,
    Set<String>? categories,
    String ends = '19:00',
  }) => HappyHourDto(
    id: id,
    days: const {.monday, .friday},
    hours: .parse(opens: '17:00', closes: ends),
    percentOff: percentOff,
    categoryIds: categories,
  );
  Future<ApiResult<void>> save(HappyHourDto happyHour) =>
      venue.boss.call(saveHappyHour, happyHour);
  Future<HappyHoursDto> saved() async =>
      (await venue.boss.call(getHappyHours, _none)).valueOrNull!;
  Future<ApiResult<OrderDto>> order(Money total, {OrderToken? token}) =>
      venue.waiter.call(
        takeOrder,
        TakeOrderRequest(
          pickupName: 'Eva',
          token: token ?? .random(),
          items: [OrderItemRequest(itemId: item.id, quantity: 2)],
          note: null,
          expectedTotal: total,
        ),
      );

  test('admins plan them, and nobody else', () async {
    expect((await save(happyHour(categories: {category.id}))).isOk, isTrue);
    final one = (await saved()).happyHours.single;
    expect(one, happyHour(id: one.id, categories: {category.id}));
    final changed = happyHour(id: one.id, percentOff: 30, ends: '02:00');
    expect((await save(changed)).isOk, isTrue);
    expect((await saved()).happyHours, [changed]);

    for (final id in ['nope', '00000000-0000-0000-0000-000000000000']) {
      final results = [
        await save(happyHour(id: id)),
        await venue.boss.call(deleteHappyHour, HappyHourIdRequest(id)),
      ];
      for (final result in results) {
        expect(result.errorOrNull?.code, ApiErrorCode.notFound);
      }
    }
    final broken = await save(happyHour(categories: {'x\u0000'}));
    expect(broken.errorOrNull?.fieldErrors, {'categoryIds': 'invalid'});
    for (final (person, code) in [
      (venue.waiter, ApiErrorCode.forbidden),
      (venue.guest, ApiErrorCode.unauthorized),
    ]) {
      final results = [
        await person.call(getHappyHours, _none),
        await person.call(saveHappyHour, happyHour()),
        await person.call(deleteHappyHour, HappyHourIdRequest(one.id!)),
      ];
      expect(results.map((result) => result.errorOrNull?.code), [
        for (final _ in results) code,
      ]);
    }
    await venue.boss.call(deleteHappyHour, HappyHourIdRequest(one.id!));
    expect((await saved()).happyHours, isEmpty);
  });

  test('there are only so many', () async {
    for (var i = 1; i < maxHappyHours; i++) {
      expect((await save(happyHour())).isOk, isTrue);
    }
    final results = await Future.wait([
      for (var i = 0; i < 3; i++) save(happyHour()),
    ]);
    expect(results.where((result) => result.isOk), hasLength(1));
    final refused = results.firstWhere((result) => !result.isOk);
    expect(refused.errorOrNull?.fieldErrors, {'happyHours': 'tooMany'});
    // What is there can still change.
    final one = (await saved()).happyHours.first;
    expect((await save(happyHour(id: one.id))).isOk, isTrue);
  });

  test('the menu costs less by the clock on the wall', () async {
    await save(happyHour(categories: {category.id, 'gone'}));
    final half = priceWithPercentOff(item.price, 50);
    for (final (time, price) in [
      (at(1, 16, 59), null),
      (at(1, 17), half),
      (at(1, 18, 59), half),
      (at(1, 19), null),
      (at(2, 17), null),
      (at(5, 17), half),
    ]) {
      now = time;
      final seen = await nowOf(item);
      expect((seen.price, seen.priceNow), (item.price, price));
      expect(await nowOf(elsewhere), elsewhere);
    }
    isOn = false;
    expect(await nowOf(item), item);
    expect((await saved()).isOn, isFalse);
  });

  test('an order has the prices of its moment, everywhere', () async {
    await save(happyHour());
    Money twice(Money price) => price + price;
    final half = priceWithPercentOff(item.price, 50);
    // Somebody still has the menu from before, or the other way round.
    for (final (time, wrong) in [
      (at(1, 17), twice(item.price)),
      (at(1, 19), twice(half)),
    ]) {
      now = time;
      expect((await order(wrong)).errorOrNull?.fieldErrors, {'items': 'price'});
    }
    now = at(1, 18, 59);
    final token = OrderToken.random();
    final placed = (await order(twice(half), token: token)).valueOrNull!;
    expect(placed.total, twice(half));
    final line = placed.lines.single;
    expect((line.unitPrice, line.fullPrice), (half, item.price));

    // The answer got lost, and meanwhile it is over.
    now = at(1, 19);
    expect((await order(twice(half), token: token)).valueOrNull, placed);
    final later = (await order(twice(item.price))).valueOrNull!;
    expect(later.lines.single.fullPrice, isNull);
    await venue.boss.call(
      deleteHappyHour,
      HappyHourIdRequest((await saved()).happyHours.single.id!),
    );
    final bills = (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    final bill = bills.bills.firstWhere(
      (bill) => bill.orders.single.id == placed.id,
    );
    expect((bill.total, bill.orders.single), (twice(half), placed));
    // An item can still go, for what it cost.
    await venue.waiter.call(
      removeOrderItem,
      RemoveOrderItemRequest(
        orderId: placed.id,
        position: 0,
        quantity: 1,
        seen: 2,
      ),
    );
    final after = (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    expect(
      after.bills
          .firstWhere((bill) => bill.orders.single.id == placed.id)
          .total,
      half,
    );
  });

  test('guests pay the price they see, also nothing', () async {
    await save(happyHour(percentOff: 100));
    now = at(1, 17);
    final result = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        pickupName: 'Eva',
        token: .random(),
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price - item.price,
      ),
    );
    final placed = result.valueOrNull!;
    expect(placed.total.minorUnits, 0);
    expect(placed.lines.single.fullPrice, item.price);
    for (final status in <OrderStatus>[.accepted, .ready, .served]) {
      await venue.waiter.call(
        setOrderStatus,
        SetOrderStatusRequest(placed.id, status: status),
      );
    }
    final open = await venue.waiter.call(getOpenBills, _none);
    expect(open.valueOrNull!.bills, isEmpty);
  });

  test('extras cost the same as always', () async {
    final name = LocalizedText(const {'en': 'Large'});
    await venue.database.menu.replace(
      MenuDto(
        categories: [
          MenuCategoryDto(
            id: 'beer',
            name: name,
            items: [
              item.copyWith(id: 'lager', optionGroupIds: ['size']),
            ],
          ),
        ],
        optionGroups: [
          OptionGroupDto(
            id: 'size',
            name: name,
            min: 0,
            max: 1,
            options: [
              MenuOptionDto(
                id: 'large',
                name: name,
                price: Money(minorUnits: 120, currencyCode: 'EUR'),
              ),
            ],
          ),
        ],
      ),
    );
    await save(happyHour(categories: {'beer'}));
    now = at(1, 17);
    final asked = await menu();
    final cart = Cart().withRequest(
      OrderItemRequest(
        itemId: 'lager',
        quantity: 1,
        optionIds: const {'large'},
      ),
      asked,
    );
    final half = priceWithPercentOff(item.price, 50).minorUnits;
    expect(cart.total!.minorUnits, half + 120);
    final placed = await venue.waiter.call(
      takeOrder,
      TakeOrderRequest(
        pickupName: 'Eva',
        token: .random(),
        items: cart.toRequests(),
        note: null,
        expectedTotal: cart.total!,
      ),
    );
    final line = placed.valueOrNull!.lines.single;
    expect(line.unitPrice, cart.total);
    expect(line.fullPrice!.minorUnits, item.price.minorUnits + 120);
  });

  test(
    'orders from before, and from an older server, have one price',
    () async {
      final url = postgres.url(await postgres.createDatabase());
      final old = Directory.systemTemp.createTempSync('migrations_');
      addTearDown(() => old.deleteSync(recursive: true));
      for (final file in Directory('migrations').listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (name.compareTo('0041') < 0) {
          file.copySync('${old.path}/$name');
        }
      }
      Future<TavernDatabase> migrated(Directory migrations) async =>
          (await TavernDatabase.open(
            {'DATABASE_URL': url},
            defaultMigrations: migrations,
            defaultAuthMigrations: Directory(
              '../../packages/realm_auth/migrations',
            ),
          ))!;
      await (await migrated(old)).close();
      final pool = openDatabase(url);
      addTearDown(pool.close);
      Future<void> add(String hash) => pool.execute('''
WITH bill AS (
  INSERT INTO bills (currency_code, is_takeaway) VALUES ('EUR', true)
  RETURNING id
), added AS (
  INSERT INTO orders (bill_id, table_name, token_hash)
  SELECT id, 'Eva', decode(repeat('$hash', 32), 'hex') FROM bill RETURNING id
)
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units)
SELECT id, 0, 'lager', '{"en": "Lager"}', 1, 380 FROM added''');
      await add('01');
      final after = await migrated(Directory('migrations'));
      addTearDown(after.close);
      await add('02');
      final orders = (await after.orders.open()).orders;
      expect(orders, hasLength(2));
      for (final order in orders) {
        expect(order.lines.single.unitPrice.minorUnits, 380);
        expect(order.lines.single.fullPrice, isNull);
      }
    },
  );
}

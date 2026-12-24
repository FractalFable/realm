import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late TableDto table;
  late MenuItemDto drink;
  late MenuItemDto food;
  setUp(() async {
    venue = await openVenue(postgres);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: 'Terrace'),
    );
    table = (await venue.boss.call(
      getTables,
      _none,
    )).valueOrNull!.tables.single;
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    MenuItemDto first(PrepStation station) => menu.categories
        .firstWhere((category) => category.station == station)
        .items
        .firstWhere((item) => item.isAvailable);
    drink = first(.bar);
    food = first(.kitchen);
  });

  Future<OrderDto> order(List<MenuItemDto> items, {String? note}) async =>
      (await venue.guest.call(
        placeOrder,
        PlaceOrderRequest(
          tableCode: table.code,
          token: .random(),
          items: [
            for (final item in items)
              OrderItemRequest(itemId: item.id, quantity: 2),
          ],
          note: note,
          expectedTotal: Money(
            minorUnits: items.fold(
              0,
              (sum, item) => sum + 2 * item.price.minorUnits,
            ),
            currencyCode: 'EUR',
          ),
        ),
      )).valueOrNull!;
  Future<List<TicketDto>> tickets() async =>
      (await venue.waiter.call(getOpenTickets, _none)).valueOrNull!.tickets;
  Future<List<(int, PrepStation)>> open() async => [
    for (final ticket in await tickets()) (ticket.number, ticket.station),
  ];
  Future<ApiResult<void>> finish(String id, PrepStation station) => venue.waiter
      .call(finishTicket, FinishTicketRequest(id, station: station));
  Future<OrderStatus?> status(String id) async => (await venue.waiter.call(
    getOpenOrders,
    _none,
  )).valueOrNull!.orders.where((order) => order.id == id).firstOrNull?.status;
  Future<ApiResult<void>> move(String id, OrderStatus status) => venue.waiter
      .call(setOrderStatus, SetOrderStatusRequest(id, status: status));

  test('each station sees its part, oldest first', () async {
    final both = await order([food, drink], note: 'No ice');
    final onlyDrink = await order([drink]);
    expect(await tickets(), [
      for (final (order, station, item, note) in [
        (both, PrepStation.bar, drink, 'No ice'),
        (both, PrepStation.kitchen, food, 'No ice'),
        (onlyDrink, PrepStation.bar, drink, null),
      ])
        TicketDto(
          orderId: order.id,
          number: order.number,
          station: station,
          table: const GuestTableDto(name: '12', zone: 'Terrace'),
          placedAt: order.placedAt,
          lines: [
            TicketLineDto(
              itemId: item.id,
              name: item.name,
              quantity: 2,
              hasRecipe: false,
            ),
          ],
          note: note,
        ),
    ]);
  });

  test('says what has a recipe, however many it has', () async {
    await order([food, drink]);
    Future<List<(String, bool)>> lines() async => [
      for (final ticket in await tickets())
        for (final line in ticket.lines) (line.itemId, line.hasRecipe),
    ];
    Future<void> write(String name, String? itemId) async {
      final request = SaveRecipeRequest(
        id: null,
        name: name,
        itemId: itemId,
        makes: null,
        ingredients: const ['1 onion'],
        steps: const [],
      );
      expect((await venue.boss.call(saveRecipe, request)).isOk, isTrue);
    }

    await write('Dough', null);
    expect(await lines(), [(drink.id, false), (food.id, false)]);
    await write('Filling', food.id);
    await write('Topping', food.id);
    expect(await lines(), [(drink.id, false), (food.id, true)]);
  });

  test('the last part makes the order ready', () async {
    final both = await order([food, drink]);
    expect((await finish(both.id, .bar)).isOk, isTrue);
    expect(await status(both.id), OrderStatus.accepted);
    expect(await open(), [(both.number, PrepStation.kitchen)]);
    expect((await finish(both.id, .kitchen)).isOk, isTrue);
    expect(await status(both.id), OrderStatus.ready);
    expect(await open(), isEmpty);
    // The app sends it again when an answer got lost.
    expect((await finish(both.id, .kitchen)).isOk, isTrue);
    expect(await status(both.id), OrderStatus.ready);
    expect((await move(both.id, .served)).isOk, isTrue);
  });

  test('both parts at once, each sent twice, make it ready', () async {
    for (var i = 0; i < 5; i++) {
      final both = await order([food, drink]);
      final results = await Future.wait([
        for (final station in [...PrepStation.values, ...PrepStation.values])
          finish(both.id, station),
      ]);
      expect(results.every((result) => result.isOk), isTrue);
      expect(await status(both.id), OrderStatus.ready);
    }
  });

  test('an order that is done or cancelled leaves the displays', () async {
    for (final next in <OrderStatus>[.ready, .served, .cancelled]) {
      final one = await order([drink]);
      await move(one.id, .accepted);
      expect(await open(), [(one.number, PrepStation.bar)]);
      await move(one.id, next);
      expect(await open(), isEmpty, reason: next.name);
      expect(
        (await finish(one.id, .bar)).errorOrNull?.code,
        ApiErrorCode.conflict,
      );
    }
  });

  test('a new station counts from the next order on', () async {
    final before = await order([drink]);
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    final drinks = menu.categories.first;
    await venue.boss.call(
      saveMenuCategory,
      SaveMenuCategoryRequest(
        id: drinks.id,
        name: drinks.name,
        station: .kitchen,
      ),
    );
    final after = await order([drink]);
    expect(await open(), [
      (before.number, PrepStation.bar),
      (after.number, PrepStation.kitchen),
    ]);
  });

  test('refuses strangers, and parts that do not exist', () async {
    final one = await order([drink]);
    final request = FinishTicketRequest(one.id, station: .bar);
    for (final result in [
      await venue.guest.call(getOpenTickets, _none),
      await venue.guest.call(finishTicket, request),
    ]) {
      expect(result.errorOrNull?.code, ApiErrorCode.unauthorized);
    }
    for (final (id, station) in [
      (one.id, PrepStation.kitchen),
      ('nonsense', PrepStation.bar),
      ('00000000-0000-4000-8000-000000000000', PrepStation.bar),
    ]) {
      expect(
        (await finish(id, station)).errorOrNull?.code,
        ApiErrorCode.notFound,
      );
    }
    expect(await status(one.id), OrderStatus.placed);
  });
}

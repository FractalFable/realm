import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

LocalizedText _en(String text) => LocalizedText({'en': text});

MenuOptionDto _option(String id, {int cents = 0}) =>
    MenuOptionDto(id: id, name: _en(id), price: _eur(cents));

/// A coffee needs milk and can have two extras. Water is just water.
final _menu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: _en('Drinks'),
      items: [
        MenuItemDto(
          id: 'coffee',
          name: _en('Coffee'),
          price: _eur(200),
          optionGroupIds: const ['milk', 'extras'],
        ),
        MenuItemDto(id: 'water', name: _en('Water'), price: _eur(100)),
      ],
    ),
  ],
  optionGroups: [
    OptionGroupDto(
      id: 'extras',
      name: _en('Extras'),
      min: 0,
      max: 2,
      options: [_option('shot', cents: 80), _option('syrup', cents: 50)],
    ),
    OptionGroupDto(
      id: 'milk',
      name: _en('Milk'),
      min: 1,
      max: 1,
      options: [_option('cow'), _option('oat', cents: 40)],
    ),
  ],
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  Future<(OpenVenue, TableCode)> open({bool itemOptions = true}) async {
    final venue = await openVenue(postgres, itemOptions: itemOptions);
    await venue.database.menu.replace(_menu);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: null),
    );
    final tables = await venue.boss.call(getTables, _none);
    return (venue, tables.valueOrNull!.tables.single.code);
  }

  PlaceOrderRequest order(
    TableCode code,
    int total,
    List<OrderItemRequest> items,
  ) => PlaceOrderRequest(
    tableCode: code,
    token: .random(),
    items: items,
    note: null,
    expectedTotal: _eur(total),
  );
  OrderItemRequest coffee(Set<String> options, {int quantity = 1}) =>
      OrderItemRequest(
        itemId: 'coffee',
        quantity: quantity,
        optionIds: options,
      );

  test('options cost what the menu says, everywhere', () async {
    final (venue, code) = await open();
    final placed = await venue.guest.call(
      placeOrder,
      order(code, 2 * 370 + 200 + 100, [
        coffee(const {'syrup', 'shot', 'oat'}, quantity: 2),
        coffee(const {'cow'}),
        OrderItemRequest(itemId: 'water', quantity: 1),
      ]),
    );
    final lines = [
      OrderLineDto(
        position: 0,
        name: _en('Coffee'),
        quantity: 2,
        unitPrice: _eur(370),
        // In the order of the groups of the item.
        options: [_en('oat'), _en('shot'), _en('syrup')],
      ),
      OrderLineDto(
        position: 1,
        name: _en('Coffee'),
        quantity: 1,
        unitPrice: _eur(200),
        options: [_en('cow')],
      ),
      OrderLineDto(
        position: 2,
        name: _en('Water'),
        quantity: 1,
        unitPrice: _eur(100),
      ),
    ];
    expect(placed.errorOrNull, isNull);
    expect(placed.valueOrNull!.lines, lines);
    expect(placed.valueOrNull!.total, _eur(1040));

    // The order keeps what it had, whatever happens to the menu.
    await venue.boss.call(deleteOptionGroup, const MenuEntryIdRequest('milk'));
    final board = await venue.waiter.call(getOpenOrders, _none);
    expect(board.valueOrNull!.orders.single.lines, lines);
    final bills = await venue.waiter.call(getOpenBills, _none);
    final bill = bills.valueOrNull!.bills.single;
    expect(bill.total, _eur(1040));
    expect(bill.orders.single.lines, lines);
    final tickets = await venue.waiter.call(getOpenTickets, _none);
    expect(
      tickets.valueOrNull!.tickets.single.lines.map((line) => line.options),
      lines.map((line) => line.options),
    );
  });

  test('refuses what the menu does not offer, or not at that price', () async {
    final (venue, code) = await open();
    await venue.waiter.call(
      setMenuOptionAvailability,
      const SetAvailabilityRequest('syrup', isAvailable: false),
    );
    for (final (what, total, item, reason) in [
      ('no milk', 200, coffee(const {}), 'unavailable'),
      ('two kinds of milk', 240, coffee(const {'cow', 'oat'}), 'unavailable'),
      ('sold out', 250, coffee(const {'cow', 'syrup'}), 'unavailable'),
      ('unknown', 200, coffee(const {'cow', 'nul\u0000'}), 'unavailable'),
      (
        'an option of another item',
        180,
        OrderItemRequest(
          itemId: 'water',
          quantity: 1,
          optionIds: const {'shot'},
        ),
        'unavailable',
      ),
      ('a free shot', 200, coffee(const {'cow', 'shot'}), 'price'),
    ]) {
      final result = await venue.guest.call(
        placeOrder,
        order(code, total, [item]),
      );
      expect(result.errorOrNull?.code, ApiErrorCode.conflict, reason: what);
      expect(result.errorOrNull?.fieldErrors, {'items': reason}, reason: what);
    }
    final board = await venue.waiter.call(getOpenOrders, _none);
    expect(board.valueOrNull!.orders, isEmpty);
  });

  test('a venue without options sells the plain item', () async {
    final (venue, code) = await open(itemOptions: false);
    final plain = await venue.guest.call(
      placeOrder,
      order(code, 200, [coffee(const {})]),
    );
    expect(plain.valueOrNull!.lines.single.options, isEmpty);
    final extra = await venue.guest.call(
      placeOrder,
      order(code, 280, [
        coffee(const {'shot'}),
      ]),
    );
    expect(extra.errorOrNull?.fieldErrors, {'items': 'unavailable'});
  });
}

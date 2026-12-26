import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

final _order = OrderDto(
  id: 'o1',
  number: 7,
  table: const GuestTableDto(name: '12', zone: 'Terrace'),
  status: .placed,
  placedAt: DateTime.utc(2030, 1, 2, 3, 4),
  lines: [
    OrderLineDto(
      name: LocalizedText(const {'en': 'Lager', 'sl': 'Pivo'}),
      quantity: 2,
      unitPrice: _eur(380),
    ),
  ],
  note: 'No ice',
  total: _eur(760),
);

final _request = PlaceOrderRequest(
  tableCode: .random(),
  token: .random(),
  items: [OrderItemRequest(itemId: 'lager', quantity: 2)],
  note: 'No ice',
  expectedTotal: _eur(760),
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('an order survives the trip', () {
    final list = OrderListDto([_order, _order.withStatus(.ready)]);
    final sent = OrderListDto.fromJson(_wire(list.toJson()));
    expect(sent, list);
    expect(sent.hashCode, list.hashCode);
    expect(_order.withStatus(.ready), isNot(_order));
  });

  test('a damaged order names the field', () {
    for (final (field, value) in [
      ('number', '7'),
      ('status', 'lost'),
      ('placedAt', 'soon'),
      ('lines', null),
    ]) {
      expect(
        () => OrderDto.fromJson({..._order.toJson(), field: value}),
        _refuses(field),
      );
    }
  });

  test('requests survive the trip', () {
    final sent = placeOrder.decodeRequest(_wire(_request.toJson()));
    expect(sent.tableCode, _request.tableCode);
    expect(sent.token, _request.token);
    expect(sent.items, _request.items);
    expect((sent.note, sent.expectedTotal), ('No ice', _eur(760)));
    final mine = MyOrdersRequest([_request.token]);
    expect(MyOrdersRequest.fromJson(_wire(mine.toJson())).tokens, mine.tokens);
    final status = SetOrderStatusRequest.fromJson(
      _wire(const SetOrderStatusRequest('o1', status: .served).toJson()),
    );
    expect((status.id, status.status), ('o1', OrderStatus.served));
  });

  test('an order that staff take survives the trip', () {
    final request = TakeOrderRequest(
      token: _request.token,
      tableId: 't1',
      items: _request.items,
      note: 'No ice',
      expectedTotal: _eur(760),
    );
    final json = _wire(request.toJson());
    final sent = takeOrder.decodeRequest(json);
    expect((sent.token, sent.tableId), (request.token, 't1'));
    expect(sent.items, request.items);
    expect((sent.note, sent.expectedTotal), ('No ice', _eur(760)));
    for (final (field, value) in [
      ('items', const <Object>[]),
      ('items', [for (var i = 0; i < 2; i++) request.items.first.toJson()]),
      ('tableId', null),
      ('token', 'short'),
    ]) {
      expect(
        () => TakeOrderRequest.fromJson({...json, field: value}),
        _refuses(field),
      );
    }

    final byName = {...json, 'pickupName': 'Eva'}..remove('tableId');
    final forEva = TakeOrderRequest.fromJson(byName);
    expect((forEva.tableId, forEva.pickupName), (null, 'Eva'));
    expect(_wire(forEva.toJson()), byName);
    expect(
      () => TakeOrderRequest.fromJson({...json, 'pickupName': 'Eva'}),
      _refuses('tableId'),
    );
    for (final bad in ['', ' Eva', 'E\nva', 'x' * 41]) {
      expect(
        () => TakeOrderRequest.fromJson({...byName, 'pickupName': bad}),
        _refuses('pickupName'),
      );
    }

    final taken = OrderDto.fromJson({..._order.toJson(), 'takenBy': 'Ana'});
    expect(taken.takenBy, 'Ana');
    expect(taken, isNot(_order));
    expect(
      OrderDto.fromJson(_wire(taken.withStatus(.ready).toJson())),
      taken.withStatus(.ready),
    );
  });

  test('an order goes to a table or to somebody who collects it', () {
    PlaceOrderRequest order({TableCode? tableCode, String? pickupName}) =>
        PlaceOrderRequest(
          tableCode: tableCode,
          pickupName: pickupName,
          token: .random(),
          items: _request.items,
          note: null,
          expectedTotal: _eur(760),
        );
    final sent = PlaceOrderRequest.fromJson(
      _wire(order(pickupName: 'Ana').toJson()),
    );
    expect((sent.tableCode, sent.pickupName), (null, 'Ana'));
    expect(_request.pickupName, isNull);
    expect(order, _refuses('tableCode'));
    expect(
      () => order(tableCode: .random(), pickupName: 'Ana'),
      _refuses('tableCode'),
    );
    for (final bad in ['', ' Ana', 'a\nb', 'x' * (maxPickupNameLength + 1)]) {
      expect(() => order(pickupName: bad), _refuses('pickupName'));
    }
  });

  test('an order to a table can have the code of the venue', () {
    final code = VenueCode('7KQ4');
    PlaceOrderRequest order({TableCode? tableCode, String? pickupName}) =>
        PlaceOrderRequest(
          tableCode: tableCode,
          pickupName: pickupName,
          venueCode: code,
          token: .random(),
          items: _request.items,
          note: null,
          expectedTotal: _eur(760),
        );
    final sent = order(tableCode: .random()).toJson();
    expect(PlaceOrderRequest.fromJson(_wire(sent)).venueCode, code);
    expect(_request.venueCode, isNull);
    expect(() => order(pickupName: 'Ana'), _refuses('venueCode'));
    expect(
      () => PlaceOrderRequest.fromJson({...sent, 'venueCode': '0000'}),
      _refuses('venueCode'),
    );
  });

  test('refuses an order that makes no sense', () {
    Map<String, Object?> item(String id, Object quantity) => {
      'itemId': id,
      'quantity': quantity,
    };
    for (final (items, field) in [
      (<Object>[], 'items'),
      ([item('a', 1), item('a', 1)], 'items'),
      ([for (var i = 0; i <= maxOrderLines; i++) item('$i', 1)], 'items'),
      ([item('a', 0)], 'quantity'),
      ([item('a', -1)], 'quantity'),
      ([item('a', maxOrderQuantity + 1)], 'quantity'),
      ([item('a', 1.5)], 'quantity'),
    ]) {
      expect(
        () =>
            PlaceOrderRequest.fromJson({..._request.toJson(), 'items': items}),
        _refuses(field),
      );
    }
    expect(
      () => MyOrdersRequest(List.generate(21, (_) => .random())),
      _refuses('tokens'),
    );
  });

  test('one item can come with different options', () {
    OrderItemRequest coffee(Set<String> options) =>
        OrderItemRequest(itemId: 'coffee', quantity: 1, optionIds: options);
    PlaceOrderRequest order(List<OrderItemRequest> items) => PlaceOrderRequest(
      tableCode: .random(),
      token: .random(),
      items: items,
      note: null,
      expectedTotal: Money(minorUnits: 200, currencyCode: 'EUR'),
    );
    final request = order([
      coffee(const {'oat', 'shot'}),
      coffee(const {'oat'}),
      coffee(const {}),
    ]);
    final json =
        jsonDecode(jsonEncode(request.toJson())) as Map<String, Object?>;
    expect(PlaceOrderRequest.fromJson(json).items, request.items);
    expect(coffee(const {}).toJson(), isNot(contains('optionIds')));
    expect(
      () => order([
        coffee(const {'oat', 'shot'}),
        coffee(const {'shot', 'oat'}),
      ]),
      throwsArgumentError,
    );
    expect(
      () => coffee({for (var i = 0; i <= 300; i++) '$i'}),
      throwsArgumentError,
    );
  });

  test('a line of an order names its options', () {
    final line = OrderLineDto(
      name: LocalizedText({'en': 'Coffee'}),
      quantity: 1,
      unitPrice: Money(minorUnits: 240, currencyCode: 'EUR'),
      options: [
        LocalizedText({'en': 'Oat milk'}),
      ],
    );
    final json = jsonDecode(jsonEncode(line.toJson())) as Map<String, Object?>;
    expect(OrderLineDto.fromJson(json), line);
    final old = OrderLineDto.fromJson(json..remove('options'));
    expect(old.options, isEmpty);
    expect(old, isNot(line));
  });

  test('an order says what staff have removed', () {
    final beer = OrderLineDto(
      name: LocalizedText({'en': 'Beer'}),
      quantity: 1,
      unitPrice: Money(minorUnits: 380, currencyCode: 'EUR'),
      position: 3,
    );
    expect(OrderLineDto.fromJson(_wire(beer.toJson())), beer);
    final order = OrderDto.fromJson({
      ..._order.toJson(),
      'removed': [beer.toJson()],
    });
    expect(order.removed, [beer]);
    expect(order, isNot(_order));
    expect(order.total, _order.total);
    expect(
      OrderDto.fromJson(_wire(order.withStatus(.ready).toJson())),
      order.withStatus(.ready),
    );
    // Older apps and servers know nothing of it.
    expect(_order.toJson(), isNot(contains('removed')));
    expect(_order.removed, isEmpty);
  });

  test('a removal is never more than there was', () {
    RemoveOrderItemRequest remove(int quantity, int seen, [int position = 0]) =>
        RemoveOrderItemRequest(
          orderId: 'a',
          position: position,
          quantity: quantity,
          seen: seen,
        );
    final json = _wire(remove(2, 3, 1).toJson());
    expect(json, {'orderId': 'a', 'position': 1, 'quantity': 2, 'seen': 3});
    expect(RemoveOrderItemRequest.fromJson(json).toJson(), json);
    expect(() => remove(0, 3), _refuses('quantity'));
    expect(() => remove(4, 3), _refuses('quantity'));
    expect(() => remove(1, 0), _refuses('seen'));
    expect(() => remove(1, maxOrderQuantity + 1), _refuses('seen'));
    expect(() => remove(1, 1, -1), _refuses('position'));
    expect(() => remove(1, 1, maxOrderLines), _refuses('position'));
    expect(
      () => RemoveOrderItemRequest.fromJson({...json, 'seen': '3'}),
      throwsArgumentError,
    );
  });
}

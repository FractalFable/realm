import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeGuestOrderRepository repository;
  late OrderTokenStore tokens;
  late List<OrderDto> placed;
  late int menuChanges;
  late CartCubit cubit;
  setUp(() {
    repository = FakeGuestOrderRepository();
    tokens = .inMemory();
    placed = [];
    menuChanges = 0;
    cubit = CartCubit(
      repository,
      tokens,
      onPlaced: placed.add,
      onMenuChanged: () => menuChanges++,
    );
    addTearDown(cubit.close);
  });

  test('counts and adds up', () {
    expect(cubit.state.cart.total, isNull);
    cubit
      ..setQuantity(lager, 2)
      ..setQuantity(soup, 1)
      ..setQuantity(lager, 3);
    final cart = cubit.state.cart;
    expect(cart.quantities.keys, [lager, soup]); // It keeps its place.
    expect((cart.count, cart.total!.minorUnits), (4, 3 * 380 + 450));
    cubit
      ..setQuantity(lager, 0)
      ..setQuantity(soup, maxOrderQuantity + 1);
    expect(cubit.state, CartOpen(Cart({soup: 1})));
  });

  test('stops at the most different items of an order', () {
    for (var i = 0; i <= maxOrderLines; i++) {
      cubit.setQuantity(sampleItem('$i', 100), 1);
    }
    expect(cubit.state.cart.quantities, hasLength(maxOrderLines));
    cubit.setQuantity(sampleItem('0', 100), 2);
    expect(cubit.state.cart.quantityOf('0'), 2);
  });

  test('sends the order and starts a new cart', () async {
    cubit
      ..setQuantity(lager, 2)
      ..note = ' No ice ';
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        CartSending(Cart({lager: 2})),
        CartOpen(Cart()),
      ]),
    );
    expect(await cubit.send(code), isTrue);
    await states;
    final request = repository.requests.single;
    expect(request.tableCode, code);
    expect(request.items, [OrderItemRequest(itemId: 'Lager', quantity: 2)]);
    expect((request.note, request.expectedTotal.minorUnits), ('No ice', 760));
    expect(cubit.note, isEmpty);
    expect(placed, hasLength(1));
    expect(tokens.load(), [request.token]);
    expect(await cubit.send(code), isFalse); // Nothing in it.
  });

  test('after a lost answer it only sends the same order again', () async {
    cubit.setQuantity(lager, 1);
    repository
      ..losesAnswer = true
      ..errors.add(offline);
    expect(await cubit.send(code), isFalse);
    final unsure = CartUnsure(Cart({lager: 1}));
    expect(cubit.state, unsure);
    cubit
      ..setQuantity(soup, 1)
      ..note = 'Too late'
      ..updateMenu(sampleMenu([soup]));
    expect(cubit.note, isEmpty);
    expect(await cubit.send(code), isFalse);
    expect(cubit.state, unsure);
    expect(tokens.load(), hasLength(1));

    // Being told to wait does not mean that the order did not arrive.
    repository.errors.add(ApiError(code: .rateLimited, message: 'Slow.'));
    expect(await cubit.retry(), isFalse);
    expect(cubit.state, unsure);
    expect(await cubit.retry(), isTrue);
    expect(repository.requests.map((r) => r.token).toSet(), hasLength(1));
    expect(repository.orders, hasLength(1));
    expect(placed, hasLength(1));
    expect(await cubit.retry(), isFalse);
  });

  test('a refused retry takes over the menu that came meanwhile', () async {
    cubit.setQuantity(lager, 1);
    repository.errors.addAll([offline, menuChanged]);
    await cubit.send(code);
    final dearer = sampleItem('Lager', 400);
    cubit.updateMenu(sampleMenu([dearer]));
    expect(cubit.state, CartUnsure(Cart({lager: 1})));
    expect(await cubit.retry(), isFalse);
    expect(cubit.state, CartRefused(Cart({dearer: 1}), menuChanged));
    // Nobody can be sure that the first try did not arrive.
    expect(tokens.load(), hasLength(1));
  });

  test('a refused order can change, and is then a new one', () async {
    cubit
      ..setQuantity(lager, 1)
      ..setQuantity(soup, 1);
    repository.errors.add(menuChanged);
    await cubit.send(code);
    expect(cubit.state, CartRefused(Cart({lager: 1, soup: 1}), menuChanged));
    expect(menuChanges, 1);
    expect(tokens.load(), isEmpty);

    final dearer = sampleItem('Lager', 400);
    cubit.updateMenu(sampleMenu([dearer, soup.copyWith(isAvailable: false)]));
    expect(cubit.state, CartRefused(Cart({dearer: 1}), menuChanged));
    expect(await cubit.send(code), isTrue);
    expect(repository.requests.last.expectedTotal.minorUnits, 400);
    expect(repository.requests.map((r) => r.token).toSet(), hasLength(2));
  });

  test('keeps the token if the page closes meanwhile', () async {
    cubit.setQuantity(lager, 1);
    final sending = cubit.send(code);
    await cubit.close();
    expect(await sending, isTrue);
    expect(placed, isEmpty);
    expect(tokens.load(), hasLength(1));
  });
}

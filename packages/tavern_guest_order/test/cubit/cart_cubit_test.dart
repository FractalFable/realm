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
      ..setQuantity(CartItem(lager), 2)
      ..setQuantity(CartItem(soup), 1)
      ..setQuantity(CartItem(lager), 3);
    final cart = cubit.state.cart;
    expect(cart.quantities.keys, [
      CartItem(lager),
      CartItem(soup),
    ]); // It keeps its place.
    expect((cart.count, cart.total!.minorUnits), (4, 3 * 380 + 450));
    cubit
      ..setQuantity(CartItem(lager), 0)
      ..setQuantity(CartItem(soup), maxOrderQuantity + 1);
    expect(cubit.state, CartOpen(Cart({CartItem(soup): 1})));
  });

  test('stops at the most different items of an order', () {
    for (var i = 0; i <= maxOrderLines; i++) {
      cubit.setQuantity(CartItem(sampleItem('$i', 100)), 1);
    }
    expect(cubit.state.cart.quantities, hasLength(maxOrderLines));
    cubit.setQuantity(CartItem(sampleItem('0', 100)), 2);
    expect(cubit.state.cart.quantityOf('0'), 2);
  });

  test('without a table, somebody has to collect the order', () async {
    cubit.setQuantity(CartItem(lager), 1);
    expect(await cubit.send(null), isFalse);
    cubit.pickupName = '  ';
    expect(await cubit.send(null), isFalse);
    expect(repository.requests, isEmpty);
    cubit.pickupName = ' Eva ';
    expect(await cubit.send(null), isTrue);
    final PlaceOrderRequest(:tableCode, :pickupName) =
        repository.requests.single;
    expect((tableCode, pickupName), (null, 'Eva'));
    expect(cubit.pickupName, ' Eva '); // Also for the next order.

    cubit.setQuantity(CartItem(lager), 1);
    expect(await cubit.send(code), isTrue);
    expect(repository.requests.last.pickupName, isNull);
  });

  test('sends the order and starts a new cart', () async {
    cubit
      ..setQuantity(CartItem(lager), 2)
      ..note = ' No ice ';
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        CartSending(Cart({CartItem(lager): 2})),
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
    cubit.setQuantity(CartItem(lager), 1);
    repository
      ..losesAnswer = true
      ..errors.add(offline);
    expect(await cubit.send(code), isFalse);
    final unsure = CartUnsure(Cart({CartItem(lager): 1}));
    expect(cubit.state, unsure);
    cubit
      ..setQuantity(CartItem(soup), 1)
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
    cubit.setQuantity(CartItem(lager), 1);
    repository.errors.addAll([offline, menuChanged]);
    await cubit.send(code);
    final dearer = sampleItem('Lager', 400);
    cubit.updateMenu(sampleMenu([dearer]));
    expect(cubit.state, CartUnsure(Cart({CartItem(lager): 1})));
    expect(await cubit.retry(), isFalse);
    expect(cubit.state, CartRefused(Cart({CartItem(dearer): 1}), menuChanged));
    // Nobody can be sure that the first try did not arrive.
    expect(tokens.load(), hasLength(1));
  });

  test('a refused order can change, and is then a new one', () async {
    cubit
      ..setQuantity(CartItem(lager), 1)
      ..setQuantity(CartItem(soup), 1);
    repository.errors.add(menuChanged);
    await cubit.send(code);
    expect(
      cubit.state,
      CartRefused(Cart({CartItem(lager): 1, CartItem(soup): 1}), menuChanged),
    );
    expect(menuChanges, 1);
    expect(tokens.load(), isEmpty);

    final dearer = sampleItem('Lager', 400);
    cubit.updateMenu(sampleMenu([dearer, soup.copyWith(isAvailable: false)]));
    expect(cubit.state, CartRefused(Cart({CartItem(dearer): 1}), menuChanged));
    expect(await cubit.send(code), isTrue);
    expect(repository.requests.last.expectedTotal.minorUnits, 400);
    expect(repository.requests.map((r) => r.token).toSet(), hasLength(2));
  });

  test('the same item with other options is another entry', () async {
    final plain = CartItem(coffee, [cow]);
    final strong = CartItem(coffee, [oat, shot]);
    cubit
      ..setQuantity(plain, 1)
      ..setQuantity(strong, 2);
    final cart = cubit.state.cart;
    expect(cart.quantities.keys, [plain, strong]);
    expect((cart.piecesOf(coffee), cart.quantityOf(strong.id)), (3, 2));
    expect(cart.total!.minorUnits, 200 + 2 * 320);
    await cubit.send(code);
    expect(repository.requests.single.items, [
      OrderItemRequest(itemId: 'Coffee', quantity: 1, optionIds: const {'Cow'}),
      OrderItemRequest(
        itemId: 'Coffee',
        quantity: 2,
        optionIds: const {'Shot', 'Oat'},
      ),
    ]);
    expect(repository.requests.single.expectedTotal.minorUnits, 840);
  });

  test('a new menu renews options, and drops what no longer goes', () {
    cubit
      ..setQuantity(CartItem(coffee, [cow]), 1)
      ..setQuantity(CartItem(coffee, [oat, shot]), 2)
      ..setQuantity(CartItem(lager), 1);
    final dearer = MenuOptionDto(
      id: 'Oat',
      name: oat.name,
      price: Money(minorUnits: 60, currencyCode: 'EUR'),
    );
    cubit.updateMenu(
      sampleMenu(
        [
          coffee,
          lager.copyWith(optionGroupIds: const ['milk']),
        ],
        groups: [
          milk.withOptions([cow.withAvailability(isAvailable: false), dearer]),
          extras,
        ],
      ),
    );
    // The first has no milk any more, and the lager would need one now.
    expect(
      cubit.state.cart,
      Cart({
        CartItem(coffee, [dearer, shot]): 2,
      }),
    );
    expect(cubit.state.cart.total!.minorUnits, 2 * 340);
  });

  test('what a guest adds from an old menu gets the new price', () {
    final dearer = sampleItem('Lager', 400);
    cubit
      ..updateMenu(sampleMenu([dearer]))
      ..setQuantity(CartItem(soup), 1)
      ..setQuantity(CartItem(lager), 1);
    expect(cubit.state, CartOpen(Cart({CartItem(dearer): 1})));
  });

  test('keeps the token if the page closes meanwhile', () async {
    cubit.setQuantity(CartItem(lager), 1);
    final sending = cubit.send(code);
    await cubit.close();
    expect(await sending, isTrue);
    expect(placed, isEmpty);
    expect(tokens.load(), hasLength(1));
  });
}

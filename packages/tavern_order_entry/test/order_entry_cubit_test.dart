import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_entry/tavern_order_entry.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'sample.dart';

void main() {
  late FakeOrderEntryRepository repository;
  late OrderEntryCubit cubit;
  late int refused;
  setUp(() async {
    refused = 0;
    repository = FakeOrderEntryRepository(sampleMenu);
    cubit = OrderEntryCubit(repository, onRefused: () => refused++);
    addTearDown(cubit.close);
    cubit.open(tables.last);
    await pumpEventQueue();
  });

  test('takes an order for a table, and starts again', () async {
    cubit
      ..setQuantity(CartItem(lager), 2)
      ..note = ' No\nice ';
    final order = await cubit.send();
    expect(order!.total, eur(760));
    final request = repository.sent.single;
    expect(request.tableId, 't12');
    expect(request.items, [OrderItemRequest(itemId: 'lager', quantity: 2)]);
    expect(request.note, 'No ice');
    expect(cubit.state.cart.isEmpty, isTrue);
    expect((cubit.state.table, cubit.note), (null, ''));

    // The next one has a token of its own.
    cubit.open(tables.first);
    await pumpEventQueue();
    cubit.setQuantity(CartItem(lager), 2);
    await cubit.send();
    expect(repository.orders, hasLength(2));
  });

  test('sends nothing while something is missing', () async {
    expect(await cubit.send(), isNull);
    cubit.open(null);
    await pumpEventQueue();
    cubit.setQuantity(CartItem(lager), 1);
    expect(await cubit.send(), isNull);
    cubit.chooseTable(tables.first);
    final menu = Completer<void>();
    repository.delay = menu.future;
    unawaited(cubit.loadMenu());
    expect(await cubit.send(), isNull);
    expect(repository.sent, isEmpty);
    menu.complete();
    await pumpEventQueue();
    expect(await cubit.send(), isNotNull);
  });

  test('takes an order for somebody without a table', () async {
    cubit
      ..setQuantity(CartItem(lager), 1)
      ..chooseNoTable();
    expect((cubit.state.table, cubit.state.isWithoutTable), (null, true));
    expect(await cubit.send(), isNull); // Nobody has said who.
    cubit.guestName = ' Eva ';
    repository.losesAnswer = true;
    expect(await cubit.send(), isNull);
    cubit
      ..guestName = 'Ana'
      ..updateTables(const []);
    final order = await cubit.retry();
    expect(
      order!.table,
      const GuestTableDto(name: 'Eva', zone: null, isTakeaway: true),
    );
    expect(repository.sent.map((sent) => sent.token).toSet(), hasLength(1));
    expect(repository.sent.last.tableId, isNull);
    expect((cubit.guestName, cubit.state.isWithoutTable), ('', false));
  });

  test('a table that somebody chooses after all counts', () async {
    cubit
      ..chooseNoTable()
      ..guestName = 'Eva'
      ..chooseTable(tables.first)
      ..setQuantity(CartItem(lager), 1);
    await cubit.send();
    final request = repository.sent.single;
    expect((request.tableId, request.pickupName), ('t1', null));
  });

  test('a venue without tables needs only a name', () async {
    cubit
      ..updateTables(const [])
      ..open(null);
    await pumpEventQueue();
    expect(cubit.state.isWithoutTable, isTrue);
    cubit.updateTables(tables);
    expect(cubit.state.isWithoutTable, isTrue);
  });

  test('a second tap does not order twice', () async {
    cubit.setQuantity(CartItem(lager), 1);
    final both = await Future.wait([cubit.send(), cubit.send()]);
    expect(both.nonNulls, hasLength(1));
    expect(repository.sent, hasLength(1));
  });

  test('after a lost answer, only the same order can go again', () async {
    cubit
      ..setQuantity(CartItem(lager), 1)
      ..note = 'Fast';
    repository.losesAnswer = true;
    expect(await cubit.send(), isNull);
    expect(cubit.state.progress, const EntryUnsure());
    final unsure = cubit.state;
    cubit
      ..setQuantity(CartItem(soup), 1)
      ..chooseTable(tables.first)
      ..note = 'Slow'
      ..open(tables.first);
    expect(cubit.state, unsure);
    expect(cubit.note, 'Fast');
    expect(await cubit.send(), isNull);

    // None of these says whether the first try arrived.
    for (final code in <ApiErrorCode>[
      .networkError,
      .rateLimited,
      .internalError,
      .unauthorized,
      .badRequest, // Such as from a proxy that gave up.
    ]) {
      repository.errors.add(ApiError(code: code, message: 'No.'));
      expect(await cubit.retry(), isNull);
      expect(cubit.state.progress, const EntryUnsure(), reason: code.name);
    }
    expect(refused, 1);
    expect((await cubit.retry())!.number, 1);
    expect(repository.orders, hasLength(1));
    expect({
      for (final request in repository.sent) request.token,
    }, hasLength(1));
    expect(await cubit.retry(), isNull);
  });

  test('a table that goes meanwhile cannot get the order', () async {
    cubit.setQuantity(CartItem(lager), 1);
    repository.errors.add(offline);
    await cubit.send();
    cubit.updateTables([tables.first]);
    expect(cubit.state.table, tables.last); // It may be there already.
    repository.errors.add(ApiError(code: .notFound, message: 'Gone.'));
    await cubit.retry();
    expect((cubit.state.table, cubit.state.isTableGone), (null, true));
    expect(await cubit.send(), isNull);
    await cubit.loadMenu();
    expect(cubit.state.isTableGone, isTrue);
    cubit.chooseTable(tables.first);
    expect(cubit.state.isTableGone, isFalse);
    expect(await cubit.send(), isNotNull);
  });

  test('a new menu takes out what is sold out, once it is refused', () async {
    cubit
      ..setQuantity(CartItem(lager), 1)
      ..setQuantity(CartItem(soup), 1);
    repository
      ..errors.add(menuChanged)
      ..menu = menuOf([item('Lager', 400)]);
    expect(await cubit.send(), isNull);
    await pumpEventQueue();
    expect(cubit.state.progress, EntryRefused(menuChanged));
    expect(cubit.state.cart.quantities.keys.single.price, eur(400));
    expect(cubit.state.canChange, isTrue);
    expect((await cubit.send())!.total, eur(400));
    expect({
      for (final request in repository.sent) request.token,
    }, hasLength(2));
  });

  test('a refused person is told so, and the order did not arrive', () async {
    final signedOut = ApiError(code: .unauthorized, message: 'No.');
    cubit.setQuantity(CartItem(lager), 1);
    repository.errors.add(signedOut);
    expect(await cubit.send(), isNull);
    expect(cubit.state.progress, EntryRefused(signedOut));
    expect(refused, 1);
  });

  test('a late menu from before does not replace a newer one', () async {
    final slow = Completer<void>();
    repository
      ..delay = slow.future
      ..menu = menuOf([soup]);
    cubit.open(tables.first);
    repository
      ..delay = null
      ..menu = sampleMenu;
    cubit.open(tables.last);
    await pumpEventQueue();
    slow.complete();
    await pumpEventQueue();
    expect(cubit.state.menu, sampleMenu);
    expect(cubit.state.table, tables.last);
  });

  test('says when there is no menu, and gets it later', () async {
    repository.menuErrors.add(offline);
    cubit.open(null);
    await pumpEventQueue();
    expect((cubit.state.menu, cubit.state.menuError), (null, offline));
    await cubit.loadMenu();
    expect((cubit.state.menu, cubit.state.menuError), (sampleMenu, null));
  });

  test('what somebody still looks at does not bring old prices back', () async {
    cubit.setQuantity(CartItem(lager), 1);
    repository.menu = menuOf([item('Lager', 400)]);
    await cubit.loadMenu();
    cubit
      ..setQuantity(CartItem(lager), 2)
      ..setQuantity(CartItem(soup), 1); // Sold out by now.
    expect(cubit.state.cart.count, 2);
    expect(cubit.state.cart.total, eur(800));
  });

  test('a menu that is on its way stays so when an order is in', () async {
    cubit.setQuantity(CartItem(lager), 1);
    final slow = Completer<void>();
    repository.delay = slow.future;
    final sending = cubit.send();
    final late = Completer<void>();
    repository.delay = late.future;
    unawaited(cubit.loadMenu());
    slow.complete();
    expect(await sending, isNotNull);
    expect(cubit.state.isLoading, isTrue);
    late.complete();
    await pumpEventQueue();
    expect(cubit.state.isLoading, isFalse);
  });

  test('stops at what one order can have', () async {
    final many = [for (var i = 0; i < maxOrderLines; i++) item('$i', 100)];
    repository.menu = menuOf([lager, ...many]);
    await cubit.loadMenu();
    cubit
      ..setQuantity(CartItem(lager), maxOrderQuantity)
      ..setQuantity(CartItem(lager), maxOrderQuantity + 1);
    expect(cubit.state.cart.count, maxOrderQuantity);
    for (final item in many) {
      cubit.setQuantity(CartItem(item), 1);
    }
    expect(cubit.state.cart.quantities, hasLength(maxOrderLines));
  });
}

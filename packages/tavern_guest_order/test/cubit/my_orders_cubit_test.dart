import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeGuestOrderRepository repository;
  late OrderTokenStore tokens;
  late DateTime now;
  MyOrdersCubit open() => MyOrdersCubit(repository, tokens, clock: () => now);
  Future<OrderToken> place() async {
    final token = OrderToken.random();
    tokens.add(token);
    await repository.place(
      PlaceOrderRequest(
        tableCode: code,
        token: token,
        items: [OrderItemRequest(itemId: 'Lager', quantity: 1)],
        note: null,
        expectedTotal: lager.price,
      ),
    );
    return token;
  }

  void move(OrderToken token, OrderStatus status) =>
      repository.orders.update(token, (order) => order.withStatus(status));

  setUp(() {
    now = DateTime.now();
    repository = FakeGuestOrderRepository();
    tokens = .inMemory();
  });

  test('finds the orders after a reload, newest first', () async {
    await place();
    await place();
    final cubit = open();
    await cubit.refresh();
    expect(cubit.state.map((order) => order.number), [2, 1]);
    await cubit.close();
  });

  testWidgets('asks again until every order is done', (tester) async {
    final token = await place();
    final cubit = open();
    await cubit.refresh();
    move(token, .accepted);
    repository.errors.add(offline); // It keeps trying.
    await tester.pump(cubit.interval);
    expect(cubit.state.single.status, OrderStatus.placed);
    await tester.pump(cubit.interval);
    expect(cubit.state.single.status, OrderStatus.accepted);
    move(token, .served);
    await tester.pump(cubit.interval);
    expect(cubit.state.single.status, OrderStatus.served);
    // Fails if there is still a timer now.
  });

  test('hides what was done long ago, but not what is still open', () async {
    final done = await place();
    await place();
    move(done, .served);
    now = now.add(const Duration(hours: 4));
    final cubit = open();
    await cubit.refresh();
    expect(cubit.state.map((order) => order.number), [2]);
    await cubit.close();
  });

  test('shows a new order at once, whatever is on its way', () async {
    await place();
    final second = repository.orders[await place()]!;
    final answer = Completer<void>();
    repository.delay = answer.future;
    final cubit = open();
    final refresh = cubit.refresh();
    cubit.add(second);
    expect(cubit.state, [second]);
    answer.complete();
    await refresh;
    await pumpEventQueue();
    expect(cubit.state.map((order) => order.number), [2, 1]);
    await cubit.close();
  });

  test('also finds the others if the added one is already done', () async {
    await place();
    final cubit = open()
      ..add(repository.orders[await place()]!.withStatus(.served));
    await pumpEventQueue();
    expect(cubit.state, hasLength(2));
    await cubit.close();
    cubit.add(cubit.state.first); // Too late, and harmless.
  });

  test('asks nothing without orders', () async {
    repository.errors.add(offline);
    final cubit = open();
    await cubit.refresh();
    expect(repository.errors, hasLength(1));
    await cubit.close();
  });
}

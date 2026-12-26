import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeOrderBoardRepository repository;
  late OrderBoardCubit cubit;
  late int rings;
  late int refusals;
  setUp(() {
    repository = FakeOrderBoardRepository([sampleOrder(1)]);
    rings = refusals = 0;
    cubit = OrderBoardCubit(
      repository,
      onArrival: () => rings++,
      onRefused: () => refusals++,
    );
    addTearDown(repository.close);
  });
  String? numbers() =>
      cubit.state.orders?.map((order) => order.number).join(' ');

  Future<void> connect() async {
    cubit.start();
    repository.say(const LiveConnected());
    await pumpEventQueue();
  }

  test('rings once for each new order, but not for the first load', () async {
    await connect();
    expect((numbers(), cubit.state.newOrders, rings), ('1', 1, 0));
    expect(cubit.state.isLive, isTrue);

    repository
      ..orders = [sampleOrder(1), sampleOrder(2), sampleOrder(3)]
      ..sayChanged();
    await pumpEventQueue();
    expect((numbers(), rings), ('1 2 3', 1));
    repository.sayChanged();
    await pumpEventQueue();
    expect(rings, 1);
    // A colleague was faster than this screen.
    repository
      ..orders = [sampleOrder(4, status: .accepted)]
      ..sayChanged();
    await pumpEventQueue();
    expect((numbers(), rings), ('4', 1));
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  test('an order that somebody takes here does not ring', () async {
    await connect();
    Future<void> arrive(List<int> numbers) async {
      repository
        ..orders = [for (final number in numbers) sampleOrder(number)]
        ..sayChanged();
      await pumpEventQueue();
    }

    // The board hears of it before the answer, or after it.
    await cubit.quietly(() async {
      await arrive([1, 2]);
      return Ok(sampleOrder(2));
    });
    await cubit.quietly(() async => Ok(sampleOrder(3)));
    await arrive([1, 2, 3]);
    expect(rings, 0);

    // Guests order meanwhile.
    await cubit.quietly(() async {
      await arrive([1, 2, 3, 4, 5]);
      expect(rings, 0);
      return Ok(sampleOrder(5));
    });
    expect(rings, 1);
    // Without an answer, nobody knows whose it is.
    await cubit.quietly(() async {
      await arrive([1, 2, 3, 4, 5, 6]);
      return Err(offline);
    });
    expect(rings, 2);
    await arrive([1, 2, 3, 4, 5, 6, 7]);
    expect(rings, 3);

    // It goes on ringing after something unexpected.
    await expectLater(
      cubit.quietly(() => throw StateError('No.')),
      throwsStateError,
    );
    await arrive([1, 2, 3, 4, 5, 6, 7, 8]);
    expect(rings, 4);
  });

  test('is quiet about the first load while staff order', () async {
    repository
      ..orders = [sampleOrder(1), sampleOrder(2)]
      ..errors.add(offline);
    cubit.start();
    await pumpEventQueue();
    expect(cubit.state.orders, isNull);
    await cubit.quietly(() async {
      await cubit.refresh();
      return Ok(sampleOrder(3));
    });
    expect(cubit.state.orders, hasLength(2));
    expect(rings, 0);
    await cubit.close();
  });

  testWidgets('asks now and then while there is no connection', (tester) async {
    cubit.start();
    await tester.pump();
    expect(repository.fetches, 1);
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 2);
    repository.say(const LiveConnected());
    await tester.pump();
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, 3);
    repository.say(const LiveLost());
    await tester.pump();
    expect(cubit.state.isLive, isFalse);
    repository.errors.add(offline);
    await tester.pump(cubit.pollEvery);
    expect((numbers(), cubit.state.error), ('1', offline));
    await tester.pump(cubit.pollEvery);
    expect(cubit.state.error, isNull);
    unawaited(cubit.close());
    await tester.pump();
  });

  test('fetches once more if something changes meanwhile', () async {
    final answer = Completer<void>();
    repository.delay = answer.future;
    cubit.start();
    repository.orders = [sampleOrder(1), sampleOrder(2)];
    for (var i = 0; i < 3; i++) {
      repository.sayChanged();
    }
    await pumpEventQueue();
    expect(repository.fetches, 1);
    answer.complete();
    await pumpEventQueue();
    expect((numbers(), repository.fetches), ('1 2', 2));
    await cubit.close();
  });

  test('moves an order on, one step at a time', () async {
    await connect();
    final order = cubit.state.orders!.single;
    final moving = cubit.move(order, .accepted);
    expect(cubit.state.moving, {order.id});
    expect(await cubit.move(order, .ready), isNull); // A double tap.
    expect(await moving, isNull);
    expect(cubit.state.orders!.single.status, OrderStatus.accepted);
    expect(cubit.state.moving, isEmpty);
    await cubit.move(order, .served);
    expect(cubit.state.orders, isEmpty);
    await cubit.close();
  });

  test('looks again after an error, and reports a refusal', () async {
    await connect();
    final order = cubit.state.orders!.single;
    final tooLate = ApiError(code: .conflict, message: 'Too late.');
    repository.errors.add(tooLate);
    repository.orders = [order.withStatus(.ready)];
    expect(await cubit.move(order, .accepted), tooLate);
    expect(cubit.state.orders!.single.status, OrderStatus.ready);
    expect(cubit.state.moving, isEmpty);
    expect(refusals, 0);

    final ended = ApiError(code: .unauthorized, message: 'Ended.');
    repository.errors.add(ended);
    await cubit.refresh();
    expect(refusals, 1);
    await cubit.close();
  });

  test('rings once for each new call, but not for the first load', () async {
    repository.calls = [sampleCall(1)];
    await connect();
    expect(cubit.state.calls, [sampleCall(1)]);
    expect(rings, 0);
    expect((cubit.state.newOrders, cubit.state.waiting), (1, 2));

    repository.calls = [sampleCall(1), sampleCall(2, kind: .bill)];
    for (var i = 0; i < 2; i++) {
      repository.sayChanged(tableCallsChangedEvent);
      await pumpEventQueue();
    }
    expect((cubit.state.waiting, rings), (3, 1));
    repository.sayChanged(billsChangedEvent); // Not about this board.
    final before = repository.fetches;
    await pumpEventQueue();
    expect(repository.fetches, before);
    repository.sayChanged(tablesChangedEvent); // A table has another name.
    await pumpEventQueue();
    expect(repository.fetches, before + 1);
    await cubit.close();
  });

  test('finishes a call once, also if its table is gone', () async {
    repository.calls = [sampleCall(1), sampleCall(2), sampleCall(3)];
    await connect();
    final [first, second, third] = cubit.state.calls!;
    final finishing = cubit.finish(first);
    expect(cubit.state.moving, {first.id});
    expect(await cubit.finish(first), isNull); // A double tap.
    expect(await finishing, isNull);
    expect(cubit.state.calls, [second, third]);

    repository.callErrors.add(offline);
    expect(await cubit.finish(second), offline);
    expect(cubit.state.calls, [second, third]);
    repository.callErrors.add(ApiError(code: .notFound, message: 'Gone.'));
    expect(await cubit.finish(second), isNull);
    expect(cubit.state.moving, isEmpty);
    await cubit.close();
  });

  test('still shows new orders if only the calls fail', () async {
    repository.calls = [sampleCall(1)];
    await connect();
    repository
      ..callErrors.add(offline)
      ..orders = [sampleOrder(1), sampleOrder(2)]
      ..sayChanged();
    await pumpEventQueue();
    expect((numbers(), cubit.state.error), ('1 2', offline));
    expect(cubit.state.calls, [sampleCall(1)]);
    await cubit.refresh();
    expect((cubit.state.error, rings), (null, 1));
    await cubit.close();
  });
}

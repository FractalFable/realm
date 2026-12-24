import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_stock/tavern_stock.dart';

import '../sample_stock.dart';

void main() {
  late FakeStockRepository repository;
  late StockCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = sampleRepository();
    cubit = StockCubit(repository, onRefused: () => refusals++);
    addTearDown(() => unawaited(cubit.close()));
    addTearDown(repository.close);
  });
  StockLevel level(String id) => (cubit.state as StockReady).stock.items
      .singleWhere((item) => item.id == id)
      .level;

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        StockFailure(offline),
        const StockLoading(),
        StockReady(StockListDto(repository.items)),
      ]),
    );
    await cubit.refresh();
    await cubit.retry();
    await states;
  });

  test('keeps old numbers when a fetch fails, and says so', () async {
    await cubit.refresh();
    repository.errors.add(offline);
    await cubit.refresh();
    final stock = StockListDto(repository.items);
    expect(cubit.state, StockReady(stock, staleBecause: offline));
    await cubit.refresh();
    expect(cubit.state, StockReady(stock));
  });

  test('fetches again after orders and changes by others', () async {
    cubit.start();
    await pumpEventQueue();
    repository
      ..items = [bottles('cola', inStock: 47)]
      ..sayEvent(ordersChangedEvent);
    await pumpEventQueue();
    expect(level('cola').inStock, 47);
    repository
      ..items = [bottles('cola', inStock: 71)]
      ..sayEvent(stockChangedEvent);
    await pumpEventQueue();
    expect(level('cola').inStock, 71);
    final fetches = repository.fetches;
    repository.sayEvent(billsChangedEvent);
    await pumpEventQueue();
    expect(repository.fetches, fetches);
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  testWidgets('asks now and then without a connection', (tester) async {
    cubit.start();
    await tester.pump();
    expect(repository.fetches, 1);
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 2);
    repository.say(const LiveConnected());
    await tester.pump();
    expect(repository.fetches, 3);
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, 3);
    repository.say(const LiveLost());
    await tester.pump();
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 4);
    unawaited(cubit.close());
    await tester.pump();
  });

  test('does not miss what changes during a fetch', () async {
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.refresh();
    repository.items = [bottles('cola', inStock: 1)];
    final second = cubit.refresh();
    slow.complete();
    await Future.wait([first, second]);
    expect(level('cola').inStock, 1);
  });

  test('has the change, also when the server refused it', () async {
    await cubit.refresh();
    await cubit.change((stock) => stock.receive('cola', 24));
    expect(level('cola').inStock, 72);
    await cubit.change((stock) => stock.openNext('lager', inStock: 3));
    expect(level('lager'), const StockLevel(inStock: 2, openMl: 50000));
    repository
      ..items = [bottles('cola', inStock: 9)]
      ..errors.add(offline);
    final result = await cubit.change((stock) => stock.delete('cola'));
    expect(result.errorOrNull, offline);
    expect(level('cola').inStock, 9);
  });

  test('says so when the server refuses the person, also late', () async {
    repository.errors.addAll([refusal, refusal, refusal]);
    await cubit.refresh();
    await cubit.loadMenu();
    expect(refusals, 2);
    final late = Completer<void>();
    repository.delay = late.future;
    final change = cubit.change((stock) => stock.delete('cola'));
    await cubit.close();
    late.complete();
    await change;
    expect(refusals, 3);
  });
}

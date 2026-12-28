import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

void main() {
  final offline = ApiError(code: .networkError, message: 'No connection.');
  late FakeCardListRepository lists;
  setUp(
    () => lists = FakeCardListRepository(
      CardLists(const {'A': CardCounts(wanted: 3)}),
    ),
  );

  blocTest<CardListsCubit, CardListsState>(
    'loads, fails, and loads again',
    build: () => CardListsCubit(lists..remote.error = offline),
    act: (cubit) async {
      await cubit.load();
      lists.remote.error = null;
      await cubit.load();
    },
    expect: () => [
      const CardListsFailure('No connection.'),
      const CardListsLoading(),
      CardListsReady(lists.remote.lists),
    ],
  );

  test('a card goes from wanted to bought to owned', () async {
    final cubit = CardListsCubit(lists);
    addTearDown(cubit.close);
    await cubit.load();
    await cubit.moveToBuyList('A', 2);
    expect(lists.remote.lists['A'], const CardCounts(wanted: 1, toBuy: 2));
    await cubit.gotFromBuyList('A', 1);
    expect(
      lists.remote.lists['A'],
      const CardCounts(owned: 1, wanted: 1, toBuy: 1),
    );
    await cubit.gotFromWantList('A', 9);
    expect(lists.remote.lists['A'], const CardCounts(owned: 2, toBuy: 1));
    await cubit.clearBuyList();
    expect(lists.remote.lists['A'], const CardCounts(owned: 2));
  });

  test('what a deck is missing goes on a list once', () async {
    final cubit = CardListsCubit(lists);
    addTearDown(cubit.close);
    await cubit.load();
    final deck = buildStarterDeck(.red);
    await cubit.addMissing(deck);
    await cubit.addMissing(deck);
    final toBuy = lists.remote.lists.counts.values.fold(
      0,
      (n, c) => n + c.toBuy,
    );
    expect(toBuy, 51);
    await cubit.addMissing(deck, onWantList: true);
    await cubit.clearWantList();
    expect(lists.remote.lists['A'], const CardCounts());
  });

  test('a refused change is taken back, with the reason', () async {
    final repository = _RefusingRepository();
    final cubit = CardListsCubit(repository);
    addTearDown(cubit.close);
    await cubit.load();
    final change = cubit.step('A', wanted: 4);
    expect((cubit.state as CardListsReady).lists['A'].wanted, 4);
    await change;
    expect(cubit.state, CardListsReady(CardLists(), problem: 'Too many.'));
  });

  test('a refresh keeps the lists in sight', () async {
    final cubit = CardListsCubit(lists);
    addTearDown(cubit.close);
    await cubit.load();
    final states = <CardListsState>[];
    final watching = cubit.stream.listen(states.add);
    addTearDown(watching.cancel);
    final other = CardLists(const {'B': CardCounts(owned: 1)});
    lists.remote.lists = other;
    await cubit.refresh();
    await pumpEventQueue();
    expect(states, [CardListsReady(other)]);
    lists.remote.error = offline;
    await cubit.refresh();
    expect(
      cubit.state,
      CardListsReady(other, isSynced: false, problem: 'No connection.'),
    );
  });

  test('answers for the last account are dropped', () async {
    final cubit = CardListsCubit(lists);
    addTearDown(cubit.close);
    final gate = Completer<void>();
    lists.remote.delay = gate.future;
    final first = cubit.load();
    final second = cubit.load();
    gate.complete();
    await Future.wait([first, second]);
    expect(cubit.state, isA<CardListsReady>());

    final slow = Completer<void>();
    lists.remote.delay = slow.future;
    final change = cubit.step('A', wanted: -2);
    lists.remote.delay = null;
    await cubit.load();
    final shown = cubit.state;
    slow.complete();
    await change;
    expect(cubit.state, shown);
  });

  test('closing while it loads is fine', () async {
    final cubit = CardListsCubit(lists);
    final loading = cubit.load();
    await cubit.close();
    await loading;
  });
}

final class _RefusingRepository implements CardListRepository {
  @override
  Future<ApiResult<CardListsCopy>> load() async =>
      Ok(CardListsCopy(CardLists()));

  @override
  Future<ApiResult<CardListsCopy>> change(List<CardStep> steps) async =>
      Err(ApiError(code: .validationFailed, message: 'Too many.'));

  @override
  Future<ApiResult<int>> addMissing(CardLists lists) async =>
      Err(ApiError(code: .validationFailed, message: 'Too many.'));
}

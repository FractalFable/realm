import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_tables/tavern_tables.dart';

import '../sample_tables.dart';

void main() {
  late FakeTableRepository repository;
  late TablesCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeTableRepository([sampleTable('1')]);
    cubit = TablesCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  List<TableDto> tables() => (cubit.state as TablesReady).list.tables;

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const TablesLoading(),
        TablesFailure(offline),
        const TablesLoading(),
        TablesReady(TableListDto(repository.tables)),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(refusals, 0);
  });

  test('after a change, it has the new code', () async {
    await cubit.load();
    final old = tables().single.code;
    await cubit.change((tables) => tables.renewCode('t1'));
    expect(tables().single.code, isNot(old));
    expect(tables(), repository.tables);
  });

  test(
    'after an error it fetches, and a failed fetch keeps the list',
    () async {
      await cubit.load();
      repository
        ..tables = const []
        ..errors.add(ApiError(code: .notFound, message: 'Gone.'));
      final result = await cubit.change((tables) => tables.delete('t1'));
      expect(result.errorOrNull?.code, ApiErrorCode.notFound);
      expect(tables(), isEmpty);
      repository.errors.add(offline);
      expect(await cubit.refresh(), offline);
      expect(tables(), isEmpty);
    },
  );

  test('forgets the list if it is unknown after a change', () async {
    await cubit.load();
    // The change arrives, but the fetch after it does not.
    await cubit.change((tables) async {
      final result = await tables.renewCode('t1');
      repository.errors.add(offline);
      return result;
    });
    expect(cubit.state, TablesFailure(offline));
    await cubit.load();
    expect(tables(), repository.tables);
  });

  test('changes at the same time both wait for the last list', () async {
    final slow = _SlowFetches([sampleTable('1'), sampleTable('2')]);
    cubit = TablesCubit(slow, onRefused: () {});
    addTearDown(cubit.close);
    var isDone = false;
    final first = cubit
        .change((tables) => tables.delete('t1'))
        .whenComplete(() => isDone = true);
    await pumpEventQueue();
    final second = cubit.change((tables) => tables.delete('t2'));
    await pumpEventQueue();
    slow.fetches.first.complete();
    await pumpEventQueue();
    expect(isDone, isFalse);
    slow.fetches.last.complete();
    await first;
    expect(tables(), isEmpty);
    await second;
  });

  test(
    'hides the list from when a code ends until there is a new one',
    () async {
      final slow = _SlowFetches([sampleTable('1')]);
      cubit = TablesCubit(slow, onRefused: () {});
      addTearDown(cubit.close);
      final old = slow.tables.single.code;
      final before = cubit.refresh();
      await pumpEventQueue();
      final change = cubit.change(
        (tables) => tables.renewCode('t1'),
        endsCode: true,
      );
      expect(cubit.state, const TablesLoading());
      slow.fetches.first.complete(); // This answer still has the old code.
      await pumpEventQueue();
      expect(cubit.state, const TablesLoading());
      slow.fetches.last.complete();
      await change;
      await before;
      expect(tables().single.code, isNot(old));
    },
  );

  for (final other in ['rename', 'delete']) {
    test('a $other meanwhile does not bring an ending code back', () async {
      repository.tables = [sampleTable('1'), sampleTable('2')];
      await cubit.load();
      final old = tables().first.code;
      final answer = Completer<void>();
      final renew = cubit.change((tables) async {
        await answer.future; // The server has not done it yet.
        return await tables.renewCode('t1');
      }, endsCode: true);
      await cubit.change(
        (tables) => other == 'delete'
            ? tables.delete('t2')
            : tables.save(const .new(id: 't2', name: '3', zone: null)),
        endsCode: other == 'delete',
      );
      expect(cubit.state, const TablesLoading());
      answer.complete();
      await renew;
      expect(tables().first.code, isNot(old));
      expect(tables(), repository.tables);
    });
  }

  test('a refused change does not load forever', () async {
    await cubit.load();
    final refusal = ApiError(code: .forbidden, message: 'No.');
    repository.errors.add(refusal);
    await cubit.change((tables) => tables.delete('t1'), endsCode: true);
    expect(cubit.state, TablesFailure(refusal));
  });

  test('says so when the server refuses the person', () async {
    await cubit.load();
    final refusal = ApiError(code: .forbidden, message: 'No.');
    repository.errors.add(refusal);
    await cubit.refresh();
    expect(refusals, 1);
    // Also when the answer comes after the person has left the section.
    final late = Completer<void>();
    repository
      ..errors.add(refusal)
      ..delay = late.future;
    final change = cubit.change((tables) => tables.delete('t1'));
    await cubit.close();
    late.complete();
    await change;
    expect(refusals, 2);
  });
}

/// Answers each fetch only when told to, with what was there when it was asked.
final class _SlowFetches extends FakeTableRepository {
  _SlowFetches(super.tables);

  final List<Completer<void>> fetches = [];

  @override
  Future<ApiResult<TableListDto>> fetch() async {
    final answer = TableListDto(tables);
    final gate = Completer<void>();
    fetches.add(gate);
    await gate.future;
    return Ok(answer);
  }
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';

import '../sample.dart';

void main() {
  late FakeGuestOrderRepository repository;
  late TableCallsCubit cubit;
  setUp(() {
    repository = FakeGuestOrderRepository();
    cubit = TableCallsCubit(repository);
  });
  tearDown(() => cubit.close());

  test('does nothing before the table is known', () async {
    await cubit.refresh();
    await cubit.call(.waiter);
    expect(cubit.state, TableCalls());
    expect(repository.calls, isEmpty);
  });

  testWidgets('asks until every call is done, and then stops', (tester) async {
    await cubit.watch(code);
    // Nothing is open, so a later error does not matter.
    repository.callErrors.add(offline);
    await tester.pump(cubit.interval * 2);
    expect(repository.callErrors, hasLength(1));
    repository.callErrors.clear();

    await cubit.call(.waiter);
    await cubit.call(.bill);
    expect(cubit.state, TableCalls(open: TableCallKind.values.toSet()));
    repository
      ..calls.remove(TableCallKind.waiter)
      ..callErrors.add(offline); // It keeps trying.
    await tester.pump(cubit.interval);
    expect(cubit.state.open, hasLength(2));
    await tester.pump(cubit.interval);
    expect(cubit.state, TableCalls(open: const {.bill}));
    repository.calls.clear();
    await tester.pump(cubit.interval);
    expect(cubit.state, TableCalls());
    // Fails if there is still a timer now.
  });

  testWidgets('stops when the code is no longer valid', (tester) async {
    repository.calls.add(.bill);
    await cubit.watch(code);
    expect(cubit.state.open, {TableCallKind.bill});
    repository.callErrors.add(ApiError(code: .notFound, message: 'Old.'));
    await tester.pump(cubit.interval);
    expect(cubit.state.open, isEmpty);
    // Fails if there is still a timer now.
  });

  testWidgets('asks again if it could not find out at first', (tester) async {
    repository
      ..calls.add(.bill)
      ..callErrors.add(offline);
    await cubit.watch(code);
    expect(cubit.state, TableCalls());
    await tester.pump(cubit.interval);
    expect(cubit.state, TableCalls(open: const {.bill}));
    repository.calls.clear();
    await tester.pump(cubit.interval);
  });

  testWidgets('a call whose answer got lost has arrived', (tester) async {
    await cubit.watch(code);
    // Finding out fails as well at first.
    repository
      ..losesAnswer = true
      ..callErrors.addAll([offline, offline]);
    await cubit.call(.waiter);
    expect(cubit.state, TableCalls(failed: (kind: .waiter, error: offline)));
    await tester.pump(cubit.interval);
    expect(cubit.state, TableCalls(open: const {.waiter}));
    repository.calls.clear();
    await tester.pump(cubit.interval);
  });

  testWidgets('says that a call failed while another one is open', (
    tester,
  ) async {
    await cubit.watch(code);
    await cubit.call(.bill);
    final tooMany = ApiError(code: .rateLimited, message: 'Wait.');
    repository.callErrors.add(tooMany);
    await cubit.call(.waiter);
    await tester.pump(cubit.interval);
    expect(
      cubit.state,
      TableCalls(open: const {.bill}, failed: (kind: .waiter, error: tooMany)),
    );
    repository.calls.clear();
    await tester.pump(cubit.interval);
  });

  test('a double tap is one call', () async {
    await cubit.watch(code);
    repository.callErrors.add(offline);
    final first = cubit.call(.waiter);
    expect(cubit.state.sending, {TableCallKind.waiter});
    await cubit.call(.waiter);
    await first;
    expect(repository.callErrors, isEmpty);
    expect(repository.calls, isEmpty);
    expect(cubit.state, TableCalls(failed: (kind: .waiter, error: offline)));
    await cubit.call(.waiter);
    expect(cubit.state, TableCalls(open: const {.waiter}));
  });

  test('an answer from before the call does not hide it', () async {
    await cubit.watch(code);
    final answer = Completer<void>();
    repository
      ..delay = answer.future
      ..callErrors.add(ApiError(code: .notFound, message: 'Slow.'));
    final refresh = cubit.refresh();
    repository.delay = null;
    await cubit.call(.waiter);
    answer.complete();
    await refresh;
    expect(cubit.state.open, {TableCallKind.waiter});
  });

  test('an answer after the page has gone is harmless', () async {
    await cubit.watch(code);
    final calling = cubit.call(.waiter);
    await cubit.close();
    await calling;
  });
}

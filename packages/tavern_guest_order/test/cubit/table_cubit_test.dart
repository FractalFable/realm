import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  test('finds the table, also after a failure', () async {
    final repository = FakeGuestOrderRepository()..errors.add(offline);
    final cubit = TableCubit(repository, code: code.value);
    addTearDown(cubit.close);
    await cubit.load();
    expect((cubit.state, cubit.code), (const TableFailure(), null));
    await cubit.load();
    expect(cubit.state, TableFound(repository.table));
    expect(cubit.code, code);
  });

  test('without a table, asks whether the venue takes orders', () async {
    final repository = FakeGuestOrderRepository()..errors.add(offline);
    final cubit = TableCubit.takeaway(
      repository,
      interval: const Duration(milliseconds: 1),
    );
    addTearDown(cubit.close);
    final states = cubit.stream.take(4).toList();
    await cubit.load();
    expect((cubit.state, cubit.canOrder), (const TableFailure(), false));
    await cubit.stream.first; // It asks again by itself.
    expect((cubit.canOrder, cubit.code), (true, null));

    repository.errors.add(offline); // The last answer stays.
    const paused = TakeawayDto(isVenueOpen: true, isPaused: true);
    repository.takeaway = paused;
    await cubit.stream.first;
    expect(cubit.canOrder, isFalse);
    const closed = TakeawayDto(isVenueOpen: false, isPaused: false);
    repository.takeaway = closed;
    await cubit.stream.first;
    expect(cubit.canOrder, isFalse);
    expect(await states, const [
      TableFailure(),
      TableTakeaway(TakeawayDto(isVenueOpen: true, isPaused: false)),
      TableTakeaway(paused),
      TableTakeaway(closed),
    ]);
  });

  test('knows an old and a damaged code', () async {
    final repository = FakeGuestOrderRepository()
      ..errors.add(ApiError(code: .notFound, message: 'Old.'));
    for (final text in [code.value, 'x', '']) {
      final cubit = TableCubit(repository, code: text);
      await cubit.load();
      expect((cubit.state, cubit.code), (const TableUnknown(), null));
      await cubit.close();
    }
  });
}

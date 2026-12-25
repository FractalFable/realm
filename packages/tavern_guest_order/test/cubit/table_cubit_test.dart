import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';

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

  test('a guest without a table orders only while the venue is open', () async {
    final repository = FakeGuestOrderRepository()..errors.add(offline);
    final cubit = TableCubit.takeaway(repository);
    addTearDown(cubit.close);
    await cubit.load();
    expect(repository.errors, hasLength(1)); // There is nothing to ask for.
    expect((cubit.state, cubit.code), (const TableLoading(), null));
    expect(cubit.canOrder, isFalse); // Nobody knows yet.
    cubit.setOpen(isOpen: false);
    expect(cubit.canOrder, isFalse);
    cubit.setOpen(isOpen: true);
    expect(cubit.canOrder, isTrue);

    repository.errors.clear();
    final atTable = TableCubit(repository, code: code.value);
    addTearDown(atTable.close);
    await atTable.load();
    atTable.setOpen(isOpen: false);
    expect(atTable.canOrder, isTrue);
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

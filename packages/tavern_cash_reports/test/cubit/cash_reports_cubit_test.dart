import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_cash_reports/tavern_cash_reports.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

final _save = SaveCashReportRequest(
  scope: .own,
  lastPaymentId: own.lastPaymentId,
  payments: null,
  cash: own.cash,
  card: own.card,
  openingFloat: eur(10000),
  counted: eur(25000),
  note: null,
);

void main() {
  late FakeCashReportRepository repository;
  late CashReportsCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = sampleRepository();
    cubit = CashReportsCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  CashReportsReady ready() => cubit.state as CashReportsReady;
  List<int> ids() => [for (final report in ready().past.reports) report.id];

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const CashReportsLoading(),
        CashReportsFailure(offline),
        const CashReportsLoading(),
        isA<CashReportsReady>(),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(ready().open.own, own);
    expect(ids(), [2, 1]);
  });

  test('a failed refresh keeps the last answer', () async {
    await cubit.load();
    repository.errors.add(offline);
    expect(await cubit.refresh(), offline);
    expect(ids(), [2, 1]);
  });

  test('drops an answer that is out of date', () async {
    await cubit.load();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.refresh();
    repository
      ..delay = null
      ..open = const OpenTakingsDto(own: null, everyone: null);
    await cubit.refresh();
    slow.complete();
    await first;
    expect(ready().open.own, isNull);
  });

  test('hands in a count, and shows it', () async {
    await cubit.load();
    final result = await cubit.save(_save);
    expect(result.valueOrNull?.id, 3);
    expect(ids(), [3, 2, 1]);
    expect(ready().open.own, isNull);
    expect(ready().open.everyone!.people, [boss]);
  });

  test('fetches again when a count is refused', () async {
    await cubit.load();
    final now = takings([ana], lastPaymentId: 10);
    repository
      ..open = OpenTakingsDto(own: now, everyone: now)
      ..errors.add(changed);
    expect((await cubit.save(_save)).errorOrNull, changed);
    expect(ready().open.own, now);
  });

  for (final (name, answer) in [
    ('saved', null),
    ('refused', changed),
    ('lost', offline),
  ]) {
    test('offers no old payments after a $name count', () async {
      await cubit.load();
      final slow = Completer<void>();
      repository.delay = slow.future;
      if (answer != null) {
        repository.errors.add(answer);
      }
      final saving = cubit.save(_save);
      repository.errors.add(offline); // For the fetch after it.
      slow.complete();
      expect((await saving).errorOrNull, answer);
      expect(cubit.state, CashReportsFailure(offline));
    });
  }

  test('only the last fetch after a count matters', () async {
    for (final isLastOk in [true, false]) {
      repository = sampleRepository();
      cubit = CashReportsCubit(repository, onRefused: () {});
      addTearDown(cubit.close);
      await cubit.load();
      final fetches = [Completer<void>(), Completer<void>()];
      final saving = cubit.save(_save);
      // The count is saved at once, and the fetch after it takes long.
      repository.delay = fetches.first.future;
      if (isLastOk) {
        repository.errors.add(offline); // For the fetch after the count.
      }
      await pumpEventQueue();
      expect(repository.errors, isEmpty);
      if (!isLastOk) {
        repository.errors.add(offline);
      }
      repository.delay = fetches.last.future;
      final last = cubit.refresh();
      fetches.last.complete();
      await pumpEventQueue();
      repository.delay = null;
      fetches.first.complete();
      await Future.wait([saving, last]);
      if (isLastOk) {
        expect(ready().open.own, isNull);
      } else {
        expect(cubit.state, CashReportsFailure(offline));
      }
    }
  });

  test('older reports never mix with a list that is new', () async {
    repository.pageSize = 1;
    await cubit.load();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final more = cubit.loadMore();
    repository
      ..delay = null
      ..reports = [report(3), ...repository.reports];
    await cubit.refresh();
    slow.complete();
    await more;
    expect(ids(), [3]);
  });

  test('adds older reports', () async {
    repository.pageSize = 1;
    await cubit.load();
    expect(ids(), [2]);
    expect(ready().past.hasMore, isTrue);
    repository.errors.add(offline);
    expect(await cubit.loadMore(), offline);
    expect(await cubit.loadMore(), isNull);
    expect(ids(), [2, 1]);
    expect(ready().past.hasMore, isFalse);
  });

  test('tells the app about a refusal, also when closed', () async {
    repository.errors.add(refused);
    await cubit.load();
    await cubit.close();
    repository.errors.add(refused);
    await cubit.save(_save);
    expect(refusals, 2);
  });
}

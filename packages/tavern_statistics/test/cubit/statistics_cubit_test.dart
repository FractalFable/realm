import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

import '../sample_statistics.dart';

void main() {
  late FakeStatisticsRepository repository;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeStatisticsRepository([sampleSales()]);
  });
  StatisticsCubit build() =>
      StatisticsCubit(repository, now: now, onRefused: () => refusals++);

  final week = SalesPeriod(.week, DateTime.utc(2026, 12, 28));
  final noTill = TillStatisticsDto(isConnected: false);
  final ready = StatisticsReady(
    week,
    SalesStatisticsDto([sampleSales()]),
    till: noTill,
  );

  blocTest<StatisticsCubit, StatisticsState>(
    'loads this week, fails, and can try again',
    setUp: () => repository.errors.add(offline),
    build: build,
    act: (cubit) async {
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      StatisticsLoading(week),
      StatisticsFailure(week, offline),
      StatisticsLoading(week),
      ready,
    ],
    verify: (_) {
      expect(repository.requests.last, [
        for (final start in week.dayStarts) start.toUtc(),
      ]);
      expect(refusals, 0);
    },
  );

  blocTest<StatisticsCubit, StatisticsState>(
    'drops the answer for a period that is no longer shown',
    build: build,
    act: (cubit) async {
      final slow = Completer<void>();
      repository.delay = slow.future;
      final first = cubit.load();
      repository
        ..delay = null
        ..currencies = [];
      await cubit.show(week.previous);
      slow.complete();
      await first;
    },
    expect: () => [
      StatisticsLoading(week),
      StatisticsLoading(week.previous),
      StatisticsReady(
        week.previous,
        SalesStatisticsDto(const []),
        till: noTill,
      ),
    ],
  );

  blocTest<StatisticsCubit, StatisticsState>(
    'a failed refresh keeps the last answer',
    build: build,
    act: (cubit) async {
      await cubit.load();
      repository.errors.add(offline);
      expect(await cubit.refresh(), offline);
    },
    expect: () => [StatisticsLoading(week), ready],
  );

  blocTest<StatisticsCubit, StatisticsState>(
    "asks for the till's sales on the same dates, and does without them",
    setUp: () => repository
      ..till = sampleTill()
      ..tillErrors.add(offline),
    build: build,
    act: (cubit) async {
      await cubit.load();
      expect(await cubit.refresh(), isNull);
      // What is there stays.
      repository.tillErrors.add(offline);
      expect(await cubit.refresh(), offline);
    },
    expect: () => [
      StatisticsLoading(week),
      StatisticsReady(week, SalesStatisticsDto([sampleSales()])),
      StatisticsReady(
        week,
        SalesStatisticsDto([sampleSales()]),
        till: sampleTill(),
      ),
    ],
    verify: (_) => expect(repository.tillRequests.last.toJson(), {
      'firstDay': '2026-12-28',
      'lastDay': '2027-01-03',
    }),
  );

  test('reports a refusal, also after it has closed', () async {
    final slow = Completer<void>();
    for (final code in [ApiErrorCode.unauthorized, ApiErrorCode.forbidden]) {
      repository.errors.add(ApiError(code: code, message: 'No.'));
    }
    final cubit = build();
    await cubit.load();
    repository.delay = slow.future;
    final late = cubit.refresh();
    await cubit.close();
    slow.complete();
    expect(await late, isNull);
    expect(refusals, 2);
    await cubit.load(); // Does nothing.
    expect(repository.requests, hasLength(2));
  });
}

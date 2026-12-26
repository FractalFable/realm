import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_activity/tavern_activity.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_activity.dart';

void main() {
  late FakeActivityRepository repository;
  late int refusals;
  // Three full parts.
  final entries = sampleEntries().take(18).toList();
  setUp(() {
    refusals = 0;
    repository = FakeActivityRepository(
      entries: entries,
      people: people,
      pageSize: 6,
    );
  });
  ActivityCubit build() =>
      ActivityCubit(repository, onRefused: () => refusals++);
  List<String> ids(ActivityCubit cubit) => [
    for (final entry in (cubit.state as ActivityReady).entries) entry.id,
  ];
  final all = [for (final entry in entries) entry.id];

  blocTest<ActivityCubit, ActivityState>(
    'loads, fails, and can try again',
    setUp: () => repository.errors.add(offline),
    build: build,
    act: (cubit) async {
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      const ActivityLoading((group: null, accountId: null), []),
      ActivityFailure((group: null, accountId: null), const [], offline),
      const ActivityLoading((group: null, accountId: null), []),
      isA<ActivityReady>().having((s) => s.people, 'people', people),
    ],
    verify: (_) => expect(refusals, 0),
  );

  test('shows older ones until there are none', () async {
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();
    expect(ids(cubit), all.take(6));
    // A second tap does nothing.
    await Future.wait([cubit.loadMore(), cubit.loadMore()]);
    expect(ids(cubit), all.take(12));
    // It stays, and can be tried again.
    repository.errors.add(offline);
    expect(await cubit.loadMore(), offline);
    expect(ids(cubit), all.take(12));
    expect((cubit.state as ActivityReady).isLoadingMore, isFalse);
    await cubit.loadMore();
    expect(ids(cubit), all);
    expect((cubit.state as ActivityReady).next, isNull);
    final before = repository.requests.length;
    await cubit.loadMore();
    expect(repository.requests, hasLength(before));
  });

  test('older ones go on with the same choice', () async {
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();
    await cubit.show((group: null, accountId: 'a1'));
    await cubit.loadMore();
    expect(repository.requests.last.accountId, 'a1');
    expect(repository.requests.last.after, isNotNull);
    expect(
      (cubit.state as ActivityReady).entries.every((e) => e.by == 'Ana'),
      isTrue,
    );
  });

  test('drops answers to what is no longer asked', () async {
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final more = cubit.loadMore();
    final money = cubit.show((group: ActivityGroup.money, accountId: null));
    repository.delay = null;
    await cubit.show((group: ActivityGroup.keys, accountId: null));
    final shown = cubit.state;
    slow.complete();
    await Future.wait([more, money]);
    expect(cubit.state, same(shown));
    expect((shown as ActivityReady).entries, hasLength(2));
  });

  test(
    'a refresh starts from the top, and keeps the log if it fails',
    () async {
      final cubit = build();
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.loadMore();
      repository.errors.add(offline);
      expect(await cubit.refresh(), offline);
      expect(ids(cubit), all.take(12));
      // Older ones that are on their way no longer fit then.
      final slow = Completer<void>();
      repository.delay = slow.future;
      final more = cubit.loadMore();
      repository.delay = null;
      expect(await cubit.refresh(), isNull);
      slow.complete();
      await more;
      expect(ids(cubit), all.take(6));
      expect((cubit.state as ActivityReady).isLoadingMore, isFalse);
    },
  );

  test('older ones wait for a refresh, also after it failed', () async {
    final cubit = build();
    addTearDown(cubit.close);
    await cubit.load();
    final slow = Completer<void>();
    repository
      ..delay = slow.future
      ..errors.add(offline);
    final refresh = cubit.refresh();
    final before = repository.requests.length;
    expect(await cubit.loadMore(), isNull);
    expect(repository.requests, hasLength(before));
    slow.complete();
    expect(await refresh, offline);
    repository.delay = null;
    await cubit.loadMore();
    expect(ids(cubit), all.take(12));
  });

  test('reports a refusal, also after it has closed', () async {
    final cubit = build();
    repository.errors.addAll([refused, refused]);
    await cubit.load();
    expect(refusals, 1);
    final slow = Completer<void>();
    repository.delay = slow.future;
    final last = cubit.refresh();
    await cubit.close();
    slow.complete();
    await last;
    expect(refusals, 2);
    await cubit.load();
    expect(repository.requests, hasLength(2));
  });
}

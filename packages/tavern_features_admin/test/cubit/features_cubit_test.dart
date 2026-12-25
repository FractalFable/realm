import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_features_admin/tavern_features_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

void main() {
  const off = ChangeFeatureRequest(feature: .events, isOn: false);
  final offline = ApiError(code: .networkError, message: 'Offline.');
  final refused = ApiError(code: .forbidden, message: 'No.');
  late FakeFeatureRepository repository;
  late int changes;
  late int refusals;
  setUp(() {
    repository = FakeFeatureRepository();
    changes = refusals = 0;
  });
  FeaturesCubit build() => FeaturesCubit(
    repository,
    onChanged: () => changes++,
    onRefused: () => refusals++,
  );
  final before = FakeFeatureRepository().features;
  final after = before.after(off);

  blocTest<FeaturesCubit, FeaturesState>(
    'loads, also after a failure',
    build: () {
      repository.errors.add(offline);
      return build();
    },
    act: (cubit) async {
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      const FeaturesLoading(),
      FeaturesFailure(offline),
      const FeaturesLoading(),
      FeaturesReady(before),
    ],
  );

  blocTest<FeaturesCubit, FeaturesState>(
    'changes a feature, one at a time',
    build: build,
    seed: () => FeaturesReady(before),
    act: (cubit) => [
      cubit.change(off),
      cubit.change(const ChangeFeatureRequest(feature: .trivia, isOn: false)),
    ].wait,
    expect: () => [FeaturesReady(before, changing: off), FeaturesReady(after)],
    verify: (_) {
      expect(repository.requests, [off]);
      expect(changes, 1);
    },
  );

  blocTest<FeaturesCubit, FeaturesState>(
    'looks again after an error, because it may have worked',
    build: () {
      repository
        ..errors.add(offline)
        ..features = after;
      return build();
    },
    seed: () => FeaturesReady(before),
    act: (cubit) async => expect(await cubit.change(off), offline),
    expect: () => [FeaturesReady(before, changing: off), FeaturesReady(after)],
    verify: (_) => expect(changes, 1),
  );

  blocTest<FeaturesCubit, FeaturesState>(
    'keeps what it had if it cannot look again',
    build: () {
      repository.errors.addAll([offline, offline]);
      return build();
    },
    seed: () => FeaturesReady(before),
    act: (cubit) => cubit.change(off),
    expect: () => [FeaturesReady(before, changing: off), FeaturesReady(before)],
  );

  blocTest<FeaturesCubit, FeaturesState>(
    'does not load while a change is on its way',
    build: build,
    seed: () => FeaturesReady(before),
    act: (cubit) => [cubit.change(off), cubit.load()].wait,
    expect: () => [FeaturesReady(before, changing: off), FeaturesReady(after)],
  );

  blocTest<FeaturesCubit, FeaturesState>(
    'reports a refusal that comes only when it looks again',
    build: () {
      repository.errors.addAll([offline, refused]);
      return build();
    },
    seed: () => FeaturesReady(before),
    act: (cubit) => cubit.change(off),
    verify: (_) => expect(refusals, 1),
  );

  blocTest<FeaturesCubit, FeaturesState>(
    'follows what others change, without a blank page',
    build: build,
    act: (cubit) async {
      cubit.watch();
      await cubit.load();
      repository
        ..features = after
        ..changeElsewhere();
      await pumpEventQueue();
      // If it cannot look, it keeps what it has.
      repository
        ..errors.add(offline)
        ..changeElsewhere();
      await pumpEventQueue();
    },
    expect: () => [
      const FeaturesLoading(),
      FeaturesReady(before),
      FeaturesReady(after),
    ],
  );

  blocTest<FeaturesCubit, FeaturesState>(
    'sees what others changed while its own change was on its way',
    build: build,
    seed: () => FeaturesReady(before),
    act: (cubit) async {
      cubit.watch();
      final answer = Completer<void>();
      repository.delay = answer.future;
      final changing = cubit.change(off);
      repository.changeElsewhere();
      await pumpEventQueue();
      answer.complete();
      await changing;
      repository.features = before; // Somebody has turned it on again.
      await pumpEventQueue();
    },
    expect: () => [
      FeaturesReady(before, changing: off),
      FeaturesReady(after),
      FeaturesReady(before),
    ],
  );

  test('reports a refusal and a change also after the page is gone', () async {
    final loading = Completer<void>();
    repository
      ..delay = loading.future
      ..errors.add(refused);
    final first = build();
    final load = first.load();
    await first.close();
    loading.complete();
    await load;
    expect(refusals, 1);

    repository.delay = null;
    final second = build();
    await second.load();
    final changing = second.change(off);
    await second.close();
    expect(await changing, isNull);
    expect(changes, 1);
    expect(await second.change(off), isNull);
    expect(changes, 1);

    final third = build();
    await third.load();
    repository.errors.add(refused);
    expect(await third.change(off), refused);
    expect(refusals, 2);
    await third.close();
  });
}

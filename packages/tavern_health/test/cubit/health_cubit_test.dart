import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_health/tavern_health.dart';

import '../sample_health.dart';

void main() {
  late FakeHealthRepository repository;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeHealthRepository(healthy());
  });
  HealthCubit build() => HealthCubit(repository, onRefused: () => refusals++);

  blocTest<HealthCubit, HealthState>(
    'loads, fails without keeping the old answer, and can try again',
    build: build,
    act: (cubit) async {
      await cubit.load();
      repository.errors.add(offline);
      await cubit.load();
      await cubit.load();
    },
    expect: () => [
      // The first loading state is the one that it starts with.
      const HealthLoading(),
      HealthReady(healthy()),
      const HealthLoading(),
      HealthFailure(offline),
      const HealthLoading(),
      HealthReady(healthy()),
    ],
    verify: (_) => expect(refusals, 0),
  );

  blocTest<HealthCubit, HealthState>(
    'drops an answer that comes after a newer one',
    build: build,
    act: (cubit) async {
      final slow = Completer<void>();
      repository.delay = slow.future;
      final first = cubit.load();
      repository
        ..delay = null
        ..health = ailing();
      await cubit.load();
      slow.complete();
      await first;
    },
    expect: () => [const HealthLoading(), HealthReady(ailing())],
  );

  test('reports a refusal, also after it has closed', () async {
    for (final code in [ApiErrorCode.unauthorized, ApiErrorCode.forbidden]) {
      repository.errors.add(ApiError(code: code, message: 'No.'));
    }
    final cubit = build();
    await cubit.load();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final late = cubit.load();
    await cubit.close();
    slow.complete();
    await late;
    expect(refusals, 2);
    await cubit.load(); // Does nothing.
  });
}

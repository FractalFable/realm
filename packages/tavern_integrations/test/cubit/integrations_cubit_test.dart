import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_integrations/tavern_integrations.dart';

import '../samples.dart';

void main() {
  late FakeIntegrationRepository repository;
  late IntegrationsCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeIntegrationRepository([saved]);
    cubit = IntegrationsCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  IntegrationKeyStatus status(IntegrationProvider provider) =>
      (cubit.state as IntegrationsReady).list.integrations
          .singleWhere((entry) => entry.status.provider == provider)
          .status;

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final list = (await FakeIntegrationRepository([saved]).fetch()).valueOrNull;
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const IntegrationsLoading(),
        IntegrationsFailure(offline),
        const IntegrationsLoading(),
        IntegrationsReady(list!),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(refusals, 0);
  });

  test('shows what was saved and deleted', () async {
    await cubit.load();
    expect((await cubit.save(.aiLlm, 'example-key-012345')).isOk, isTrue);
    await pumpEventQueue();
    expect(repository.lastKey, 'example-key-012345');
    expect(status(.aiLlm).keyHint, '...2345');
    expect((await cubit.delete(.payments)).isOk, isTrue);
    await pumpEventQueue();
    expect(status(.payments).isConfigured, isFalse);
  });

  test(
    'fetches again after an error, and keeps the list if that fails',
    () async {
      await cubit.load();
      repository.errors.addAll([offline, offline]);
      expect((await cubit.delete(.payments)).isErr, isTrue);
      await pumpEventQueue();
      expect(status(.payments).isConfigured, isTrue);
    },
  );

  test('says when the server no longer accepts the admin', () async {
    repository.errors.add(notConfirmed);
    await cubit.load();
    expect(refusals, 1);
    repository.errors.add(notConfirmed);
    await cubit.save(.sms, 'example');
    expect(refusals, 2);
    await pumpEventQueue();
    expect(refusals, 2);
  });

  test('a refusal after closing still counts', () async {
    await cubit.load();
    final late = Completer<void>();
    repository
      ..delay = late.future
      ..errors.add(notConfirmed);
    final change = cubit.delete(.payments);
    await cubit.close();
    late.complete();
    expect((await change).isErr, isTrue);
    expect(refusals, 1);
    await expectLater(cubit.load(), completes);
  });

  test('an older answer does not replace a newer one', () async {
    final late = Completer<void>();
    repository
      ..delay = late.future
      ..errors.add(offline);
    final first = cubit.load();
    repository.delay = null;
    await cubit.load();
    late.complete();
    await first;
    expect(cubit.state, isA<IntegrationsReady>());
  });
}

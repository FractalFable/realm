import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_venue_code/tavern_venue_code.dart';

final _offline = ApiError(code: .networkError, message: 'Offline.');

void main() {
  late FakeVenueCodeRepository repository;
  late VenueCodeCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeVenueCodeRepository();
    cubit = VenueCodeCubit(repository, onRefused: () => refusals++);
    addTearDown(() => unawaited(cubit.close()));
    addTearDown(repository.close);
  });

  test('loads, fails, and can try again', () async {
    repository.errors.add(_offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        VenueCodeFailure(_offline),
        const VenueCodeLoading(),
        VenueCodeReady(VenueCode('7KQ4')),
      ]),
    );
    await cubit.refresh();
    await cubit.retry();
    await states;
  });

  test('hears when somebody else changes the code', () async {
    cubit.start();
    await pumpEventQueue();
    repository.changeElsewhere('W2XY');
    await pumpEventQueue();
    expect(cubit.state, VenueCodeReady(VenueCode('W2XY')));
    await cubit.close();
    expect(repository.isListening, isFalse);
  });

  test('an old answer does not bring the old code back', () async {
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.refresh();
    repository
      ..delay = null
      ..changeElsewhere('W2XY');
    await cubit.refresh();
    slow.complete();
    await first;
    expect(cubit.state, VenueCodeReady(VenueCode('W2XY')));
  });

  test('makes a new code, or says why not', () async {
    await cubit.refresh();
    repository.errors.add(_offline);
    expect(await cubit.renew(), _offline);
    expect(cubit.state, VenueCodeReady(VenueCode('7KQ4')));
    expect(await cubit.renew(), isNull);
    expect(cubit.state, VenueCodeReady(repository.code.code));
    expect(repository.code.code, isNot(VenueCode('7KQ4')));
  });

  test('reports when the session has ended, also after closing', () async {
    final refusal = ApiError(code: .unauthorized, message: 'No.');
    repository.errors.addAll([refusal, refusal]);
    await cubit.refresh();
    expect(refusals, 1);
    final last = cubit.refresh();
    await cubit.close();
    await last;
    expect(refusals, 2);
  });

  testWidgets('asks now and then without a connection', (tester) async {
    cubit.start();
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 2);
    repository.say(const LiveConnected());
    await tester.pump();
    expect(repository.fetches, 3);
    await tester.pump(cubit.pollEvery * 3);
    expect(repository.fetches, 3);
    repository.say(const LiveLost());
    await tester.pump(cubit.pollEvery);
    expect(repository.fetches, 4);
    repository.say(const LiveConnected()); // Stops the timer.
    await tester.pump();
  });
}

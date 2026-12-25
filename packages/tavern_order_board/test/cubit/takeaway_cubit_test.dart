import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

const _open = TakeawayDto(isVenueOpen: true, isPaused: false);
const _paused = TakeawayDto(isVenueOpen: true, isPaused: true);
final _offline = ApiError(code: .networkError, message: 'Offline.');

void main() {
  late FakeOrderBoardRepository repository;
  late TakeawayCubit cubit;
  late int refusals;
  setUp(() {
    repository = FakeOrderBoardRepository();
    refusals = 0;
    cubit = TakeawayCubit(repository, onRefused: () => refusals++);
    addTearDown(repository.close);
  });

  testWidgets('hears about a pause, and asks again for the closing time', (
    tester,
  ) async {
    cubit.start();
    await tester.pump();
    expect(cubit.state, const TakeawayReady(_open));
    repository
      ..takeaway = _paused
      ..sayChanged(); // Not about this.
    await tester.pump();
    expect(cubit.state, const TakeawayReady(_open));
    repository.sayChanged(takeawayChangedEvent);
    await tester.pump();
    expect(cubit.state, const TakeawayReady(_paused));

    const closed = TakeawayDto(isVenueOpen: false, isPaused: true);
    repository.takeaway = closed;
    await tester.pump(cubit.pollEvery);
    expect(cubit.state, const TakeawayReady(closed));
    repository.takeawayErrors.add(_offline);
    await tester.pump(cubit.pollEvery);
    expect(cubit.state, const TakeawayFailure());
    repository.say(const LiveConnected());
    await tester.pump();
    expect(cubit.state, const TakeawayReady(closed));
    unawaited(cubit.close()); // Waiting for it would stop the test's clock.
    await tester.pump();
    expect(repository.isListening, isFalse);
  });

  test('pauses once, and takes orders again', () async {
    addTearDown(cubit.close);
    expect(await cubit.setPaused(isPaused: true), isNull); // Nothing is known.
    expect(repository.takeaway, _open);
    await cubit.refresh();
    final answer = Completer<void>();
    repository.delay = answer.future;
    final first = cubit.setPaused(isPaused: true);
    expect(cubit.state, const TakeawayReady(_open, isChanging: true));
    // The event about the change can be faster than the answer to it.
    repository.delay = null;
    await cubit.refresh();
    expect(cubit.state, const TakeawayReady(_paused, isChanging: true));
    await cubit.setPaused(isPaused: false); // Tapped twice.
    expect(repository.takeaway, _paused);
    answer.complete();
    expect(await first, isNull);
    expect(cubit.state, const TakeawayReady(_paused));
    expect(await cubit.setPaused(isPaused: false), isNull);
    expect(cubit.state, const TakeawayReady(_open));
  });

  test('says why it failed, and what is true then', () async {
    addTearDown(cubit.close);
    await cubit.refresh();
    repository.takeawayErrors.add(_offline);
    expect(await cubit.setPaused(isPaused: true), _offline);
    expect((cubit.state, refusals), (const TakeawayReady(_open), 0));
    final refused = ApiError(code: .unauthorized, message: 'No.');
    repository.takeawayErrors.add(refused);
    expect(await cubit.setPaused(isPaused: true), refused);
    expect(refusals, 1);
  });
}

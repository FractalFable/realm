import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';

import '../sample_game.dart';
import '../sample_questions.dart';

void main() {
  late FakeTriviaHostRepository repository;
  late TriviaHostCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeTriviaHostRepository(game: game(.lobby));
    addTearDown(repository.close);
    cubit = TriviaHostCubit(repository, onRefused: () => refusals++);
  });

  void sayChanged(String type) => repository.say(
    LiveReceived(
      LiveEvent(type: type, eventId: '1', occurredAt: DateTime.utc(2026)),
    ),
  );

  testWidgets('asks now and then until it hears the server', (tester) async {
    cubit.listen();
    await tester.pump();
    expect(cubit.state.game, game(.lobby));
    expect(repository.fetches, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(repository.fetches, 2);
    repository.say(const LiveConnected());
    await tester.pump(const Duration(seconds: 20));
    expect(repository.fetches, 3);
    sayChanged(ordersChangedEvent);
    await tester.pump();
    expect(repository.fetches, 3);
    sayChanged(triviaChangedEvent);
    await tester.pump();
    expect(repository.fetches, 4);
    repository.say(const LiveLost());
    await tester.pump(const Duration(seconds: 5));
    expect(repository.fetches, 5);
    unawaited(cubit.close());
    await tester.pump();
    expect(repository.isListening, isFalse);
  });

  test('hosts a quiz from the start to the end', () async {
    repository
      ..game = null
      ..script.addAll([game(.lobby), game(.question), game(.finished)]);
    await cubit.refresh();
    expect(cubit.state.quiz, const TriviaStateDto(null));
    expect(await cubit.start(count: 2, seconds: 20), isNull);
    expect(cubit.state.game?.phase, TriviaPhase.lobby);
    expect(await cubit.advance(cubit.state.game!), isNull);
    expect(cubit.state.game?.phase, TriviaPhase.question);
    expect(await cubit.end(cubit.state.game!), isNull);
    expect(cubit.state.game, isNull);
    expect(cubit.state.quiz?.game?.phase, TriviaPhase.finished);
    final [start, advance, end] = repository.requests;
    expect((start as StartTriviaRequest).toJson(), {'count': 2, 'seconds': 20});
    expect((advance as AdvanceTriviaRequest).toJson(), {
      'gameId': 'g1',
      'phase': 'lobby',
      'number': 0,
    });
    expect(end, 'g1');
  });

  test('does one thing at a time', () async {
    await cubit.refresh();
    repository.script.add(game(.question));
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.advance(game(.lobby));
    expect(cubit.state.isBusy, isTrue);
    expect(await cubit.advance(game(.lobby)), isNull);
    slow.complete();
    await first;
    expect(cubit.state.isBusy, isFalse);
    expect(repository.requests, hasLength(1));
  });

  test('fetches after an error, and keeps the quiz while offline', () async {
    await cubit.refresh();
    repository
      ..errors.addAll([full, null])
      ..game = game(.reveal);
    expect(await cubit.start(count: 2, seconds: 20), full);
    expect(cubit.state.game?.phase, TriviaPhase.reveal);
    repository.errors.addAll([offline, offline]);
    expect(await cubit.advance(cubit.state.game!), offline);
    expect(cubit.state.game?.phase, TriviaPhase.reveal);
    expect(cubit.state.error, offline);
    await cubit.refresh();
    expect(cubit.state.error, isNull);
  });

  test('fetches once more if something changes meanwhile', () async {
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.refresh();
    repository.game = game(.question);
    unawaited(cubit.refresh());
    unawaited(cubit.refresh());
    slow.complete();
    await first;
    expect(cubit.state.game?.phase, TriviaPhase.question);
    expect(repository.fetches, 2);
  });

  test('says so when the server refuses the person, also late', () async {
    final slow = Completer<void>();
    repository
      ..errors.add(forbidden)
      ..delay = slow.future;
    final late = cubit.advance(game(.lobby));
    await cubit.close();
    slow.complete();
    await late;
    expect(refusals, 1);
  });
}

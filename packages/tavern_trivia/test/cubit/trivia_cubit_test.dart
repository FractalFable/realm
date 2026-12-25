import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_trivia/tavern_trivia.dart';

import '../sample_trivia.dart';

void main() {
  late FakeTriviaRepository repository;
  late TriviaCubit cubit;
  setUp(() {
    repository = FakeTriviaRepository();
    cubit = TriviaCubit(repository, code: sampleCode);
  });

  testWidgets('asks more often while the guest plays', (tester) async {
    cubit.start();
    await tester.pump();
    expect((repository.fetches, cubit.state.game), (1, null));
    repository.game = game(.lobby);
    await tester.pump(const Duration(seconds: 14));
    expect(repository.fetches, 1);
    await tester.pump(const Duration(seconds: 1));
    expect((repository.fetches, cubit.state.game), (2, game(.lobby)));
    expect(repository.joins, isEmpty);

    repository.joined = game(.lobby, mine: mine());
    cubit.play();
    await tester.pump();
    expect(repository.joins, [TableCode(value: sampleCode)]);
    expect(cubit.state.game?.mine, mine());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(repository.fetches, 8);

    cubit.leave();
    await tester.pump(const Duration(seconds: 1));
    final before = repository.fetches;
    await tester.pump(const Duration(seconds: 14));
    expect(repository.fetches, before);
    unawaited(cubit.close());
    await tester.pump(const Duration(seconds: 60));
    expect(repository.fetches, before);
  });

  testWidgets('joins each quiz once, and tries again after an error', (
    tester,
  ) async {
    repository
      ..game = game(.lobby)
      ..errors.addAll([null, offline]);
    cubit.play();
    await tester.pump();
    expect(repository.joins, hasLength(1));
    expect(cubit.state.problem, TriviaProblem.offline);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.joins, hasLength(2));
    expect(cubit.state.problem, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.joins, hasLength(2));
    repository.game = game(.finished);
    await tester.pump(const Duration(seconds: 1));
    repository.game = game(.lobby, id: 'g2');
    await tester.pump(const Duration(seconds: 1));
    expect(repository.joins, hasLength(3));
    unawaited(cubit.close());
    await tester.pump();
  });

  test('answers once, and shows what the server makes of it', () async {
    repository
      ..game = game(.question, mine: mine())
      ..answered = game(.question, mine: mine(answer: 1));
    cubit.start();
    await pumpEventQueue();
    final slow = Completer<void>();
    repository.delay = slow.future;
    final first = cubit.answer(1);
    expect(cubit.state.sending, 1);
    await cubit.answer(0);
    slow.complete();
    await first;
    expect(cubit.state.sending, isNull);
    expect(cubit.state.game?.mine?.answer, 1);
    await cubit.answer(0);
    final request = repository.answers.single;
    expect((request.gameId, request.number, request.answer), ('g1', 1, 1));
    await cubit.close();
  });

  test('says why an answer does not count, until it does not matter', () async {
    repository.game = game(.question, mine: mine());
    cubit.start();
    await pumpEventQueue();
    repository.errors.add(offline);
    await cubit.answer(1);
    expect(cubit.state.problem, TriviaProblem.notSent);
    cubit.start();
    await pumpEventQueue();
    expect(cubit.state.problem, TriviaProblem.notSent);
    // It had arrived after all.
    repository.game = game(.question, mine: mine(answer: 1));
    cubit.start();
    await pumpEventQueue();
    expect(cubit.state.problem, isNull);

    repository
      ..game = game(.question, number: 2, mine: mine())
      ..errors.addAll([null, late]);
    cubit.start();
    await pumpEventQueue();
    await cubit.answer(1);
    expect(cubit.state.problem, TriviaProblem.tooLate);
    repository.game = game(.reveal, number: 2, mine: mine());
    cubit.start();
    await pumpEventQueue();
    expect(cubit.state.problem, isNull);
    await cubit.close();
  });

  test('an old answer of the server never undoes a newer one', () async {
    repository.game = game(.question, mine: mine());
    cubit.start();
    await pumpEventQueue();
    final slow = Completer<void>();
    repository.delay = slow.future;
    cubit.start(); // Still sees the question as open.
    await pumpEventQueue();
    repository
      ..delay = null
      ..answered = game(.question, mine: mine(answer: 0));
    await cubit.answer(0);
    slow.complete();
    await pumpEventQueue();
    expect(cubit.state.game?.mine?.answer, 0);
    await cubit.close();
  });

  test('a slow answer never locks the next question', () async {
    repository.game = game(.question, mine: mine());
    cubit.start();
    await pumpEventQueue();
    final slow = Completer<void>();
    repository
      ..delay = slow.future
      ..errors.add(offline);
    final first = cubit.answer(1);
    repository
      ..delay = null
      ..game = game(.question, number: 2, mine: mine());
    cubit.start();
    await pumpEventQueue();
    expect(cubit.state.sending, isNull);
    final second = Completer<void>();
    repository
      ..delay = second.future
      ..answered = game(.question, number: 2, mine: mine(answer: 0));
    final next = cubit.answer(0);
    slow.complete();
    await first;
    expect((cubit.state.sending, cubit.state.problem), (0, null));
    second.complete();
    await next;
    expect(cubit.state.game?.mine?.answer, 0);
    await cubit.close();
  });

  test('an answer that arrived stays, whatever comes in between', () async {
    final open = game(.question, mine: mine());
    repository.game = open;
    cubit.start();
    await pumpEventQueue();
    final slow = Completer<void>();
    repository
      ..delay = slow.future
      ..answered = game(.question, mine: mine(answer: 1));
    final sent = cubit.answer(1);
    // The next look at the quiz was before the server had the answer.
    repository
      ..delay = null
      ..game = open;
    cubit.start();
    await pumpEventQueue();
    slow.complete();
    await sent;
    expect((cubit.state.sending, cubit.state.game), (1, open));
    await cubit.answer(0);
    expect(repository.answers, hasLength(1));
    repository.game = game(.question, mine: mine(answer: 1));
    cubit.start();
    await pumpEventQueue();
    expect(cubit.state.sending, isNull);
    expect(cubit.state.game?.mine?.answer, 1);
    await cubit.close();
  });

  test('a lost reply says nothing if the answer has arrived', () async {
    for (final error in [offline, late]) {
      final trivia = TriviaCubit(repository, code: sampleCode);
      repository
        ..delay = null
        ..game = game(.question, mine: mine());
      trivia.start();
      await pumpEventQueue();
      final slow = Completer<void>();
      repository
        ..delay = slow.future
        ..errors.add(error);
      final sent = trivia.answer(1);
      repository
        ..delay = null
        ..game = game(.question, mine: mine(answer: 1));
      trivia.start();
      await pumpEventQueue();
      slow.complete();
      await sent;
      expect(trivia.state.problem, isNull);
      expect(trivia.state.game?.mine?.answer, 1);
      await trivia.close();
    }
  });

  testWidgets('goes on closely if another page has opened', (tester) async {
    cubit
      ..play()
      ..play()
      ..leave();
    await tester.pump();
    final before = repository.fetches;
    await tester.pump(const Duration(seconds: 1));
    expect(repository.fetches, before + 1);
    unawaited(cubit.close());
    await tester.pump();
  });

  test('keeps the quiz while offline', () async {
    repository.game = game(.lobby);
    cubit.start();
    await pumpEventQueue();
    repository.errors.add(offline);
    cubit.start();
    await pumpEventQueue();
    expect(cubit.state.game, game(.lobby));
    expect(cubit.state.problem, TriviaProblem.offline);
    await cubit.close();
  });

  test('knows when the card is out of date', () async {
    repository
      ..game = game(.lobby)
      ..errors.addAll([null, unknown]);
    cubit.play();
    await pumpEventQueue();
    expect(cubit.state.problem, TriviaProblem.unknownTable);
    cubit.play();
    await pumpEventQueue();
    expect(cubit.state.problem, TriviaProblem.unknownTable);
    expect(repository.joins, hasLength(1));
    await cubit.close();

    final damaged = TriviaCubit(repository, code: 'x')..play();
    await pumpEventQueue();
    expect(damaged.state.problem, TriviaProblem.unknownTable);
    expect(repository.joins, hasLength(1));
    await damaged.close();
  });
}

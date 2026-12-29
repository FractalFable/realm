import 'dart:async';

import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../runs.dart';

typedef _Answer = Completer<ApiResult<OnlineArenaDto>>;

void main() {
  final engine = ArenaEngine(buildDefaultCorsairCatalog());
  final ready = online(engine, drafted(engine));
  final waiting = online(engine, drafted(engine), waitedMs: 0);
  final paired = online(engine, drafted(engine), matchId: 'm1');

  late FakeOnlineArenaRepository repository;
  late List<_Answer> asked;
  late List<ArenaStepRequest?> steps;
  late List<String> opened;
  late OnlineArenaCubit cubit;

  setUp(() {
    asked = [];
    steps = [];
    opened = [];
    repository = FakeOnlineArenaRepository(
      isSignedIn: true,
      answer: (_, step) {
        steps.add(step);
        final answer = _Answer();
        asked.add(answer);
        return answer.future;
      },
    );
  });

  /// Creates [cubit] in the test, because the clock of a test does not move what
  /// was made before it.
  void open(String name, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(name, (tester) async {
        cubit = OnlineArenaCubit(
          engine: engine,
          repository: repository,
          onMatchFound: opened.add,
        );
        await body(tester);
        await cubit.close();
      });

  OnlineArenaReady shown() => cubit.state as OnlineArenaReady;

  Future<void> answer(WidgetTester tester, OnlineArenaDto arena) async {
    asked.last.complete(Ok(arena));
    await tester.pump();
  }

  Future<void> fail(WidgetTester tester, [String text = 'No.']) async {
    asked.last.complete(
      Err(ApiError(code: .serviceUnavailable, message: text)),
    );
    await tester.pump();
  }

  Future<void> load(WidgetTester tester, OnlineArenaDto arena) async {
    unawaited(cubit.load());
    await tester.pump();
    await answer(tester, arena);
  }

  open('nobody has a run without an account', (tester) async {
    repository.isSignedIn = false;
    await cubit.refresh();
    expect(cubit.state, isA<OnlineArenaLoading>());
    await cubit.load();
    expect(cubit.state, isA<OnlineArenaSignedOut>());
    repository.isServerGone = true;
    await cubit.load();
    expect(cubit.state, isA<OnlineArenaFailure>());
    expect(repository.calls, isEmpty);
  });

  open('a step counts for the offer that the player saw', (tester) async {
    await load(tester, online(engine, begun(engine)));
    final view = shown().view!;
    expect(view.offer!.cards, engine.offerIn(begun(engine))!.cards);
    cubit
      ..take(PickArenaCard(view.offer!.cards.first.id), seen: view)
      // Until the answer is here, there is no other step.
      ..take(PickArenaCard(view.offer!.cards.last.id), seen: view);
    await tester.pump();
    expect(shown().view!.isBusy, isTrue);
    expect(repository.calls, ['load', 'take']);
    expect(steps.last!.runId, 'run');
    expect(steps.last!.seen, view.run.steps);
    final next = engine.pick(begun(engine), view.offer!.cards.first.id);
    await answer(tester, online(engine, next));
    expect(shown().view!.run.steps, next.steps);
    expect(shown().view!.isBusy, isFalse);
  });

  open('a step that failed says so, and can be taken again', (tester) async {
    await load(tester, online(engine, begun(engine)));
    final view = shown().view!;
    cubit.take(PickArenaCard(view.offer!.cards.first.id), seen: view);
    await tester.pump();
    await fail(tester);
    expect(repository.calls.last, 'load');
    await answer(tester, online(engine, begun(engine)));
    expect(shown().problem, 'No.');
    expect(shown().isBusy, isFalse);

    // Without a connection, what was there stays.
    cubit.take(PickArenaCard(view.offer!.cards.first.id), seen: view);
    await tester.pump();
    expect(shown().problem, isNull);
    await fail(tester, 'Gone.');
    await fail(tester, 'Gone, too.');
    expect(shown().problem, 'Gone.');
    expect(shown().isBusy, isFalse);
    expect(shown().view!.run.steps, view.run.steps);
  });

  open('a step whose answer got lost is no failure', (tester) async {
    await load(tester, online(engine, begun(engine)));
    final view = shown().view!;
    cubit.take(PickArenaCard(view.offer!.cards.first.id), seen: view);
    await tester.pump();
    await fail(tester);
    final next = engine.pick(begun(engine), view.offer!.cards.first.id);
    await answer(tester, online(engine, next));
    expect(shown().problem, isNull);
    expect(shown().view!.run.steps, next.steps);
  });

  open('who waits asks again and again, and the match opens once', (
    tester,
  ) async {
    await load(tester, ready);
    unawaited(cubit.find());
    await tester.pump();
    await answer(tester, waiting);
    expect(shown().waited, Duration.zero);
    expect(repository.calls, ['load', 'find']);
    await tester.pump(OnlineArenaDto.askInterval);
    expect(repository.calls, ['load', 'find', 'find']);
    // One that fails is no reason to give up.
    await fail(tester);
    await fail(tester);
    expect(shown().waited, Duration.zero);
    await tester.pump(OnlineArenaDto.askInterval);
    expect(repository.calls.last, 'find');
    await answer(tester, paired);
    expect(opened, ['m1']);
    expect(shown().matchId, 'm1');
    expect(cubit.hasMatch('m1'), isTrue);
    await tester.pump(OnlineArenaDto.askInterval * 3);
    unawaited(cubit.refresh());
    await tester.pump();
    await answer(tester, paired);
    expect(opened, ['m1']);
    expect(repository.calls.where((call) => call == 'find'), hasLength(3));
  });

  open('a match from before is not opened by itself', (tester) async {
    await load(tester, paired);
    expect(opened, isEmpty);
    expect(cubit.hasMatch('m1'), isTrue);
  });

  open('a match that begins while the cards change is opened', (tester) async {
    await load(tester, waiting);
    expect(cubit.isWaiting, isTrue);
    await cubit.close();
    // A question that was open all the time does no harm.
    cubit.take(const RetireFromArena(), seen: shown().view!);
    expect(repository.calls, ['load']);

    cubit = OnlineArenaCubit(
      engine: engine,
      repository: repository,
      onMatchFound: opened.add,
      wasWaiting: true,
    );
    unawaited(cubit.load());
    await tester.pump();
    expect(cubit.isWaiting, isTrue);
    await answer(tester, paired);
    expect(opened, ['m1']);
    expect(cubit.isWaiting, isFalse);
  });

  open('a search from before goes on after a reload', (tester) async {
    await load(tester, waiting);
    await tester.pump(OnlineArenaDto.askInterval);
    expect(repository.calls, ['load', 'find']);
    await answer(tester, paired);
    expect(opened, ['m1']);
  });

  open('stopping wins over a question on its way', (tester) async {
    await load(tester, waiting);
    await tester.pump(OnlineArenaDto.askInterval);
    unawaited(cubit.stop());
    await tester.pump();
    // It has to wait for its turn, or the older answer would come last.
    expect(repository.calls.last, 'find');
    await answer(tester, waiting);
    expect(shown().isBusy, isTrue);
    expect(repository.calls.last, 'stop');
    await answer(tester, ready);
    expect(shown().waited, isNull);
    expect(shown().isBusy, isFalse);
    await tester.pump(OnlineArenaDto.askInterval * 2);
    expect(repository.calls.last, 'stop');
  });

  open('who stops too late gets the match', (tester) async {
    await load(tester, waiting);
    unawaited(cubit.stop());
    await tester.pump();
    await answer(tester, paired);
    expect(opened, ['m1']);
  });

  for (final isGood in [true, false]) {
    open(
      'an answer for the last account is dropped, ${isGood ? 'good' : 'bad'}',
      (tester) async {
        await load(tester, waiting);
        await tester.pump(OnlineArenaDto.askInterval);
        final late = asked.last;
        repository.isSignedIn = false;
        await cubit.load();
        expect(cubit.state, isA<OnlineArenaSignedOut>());
        repository.isSignedIn = true;
        unawaited(cubit.load());
        await tester.pump();
        late.complete(
          isGood
              ? Ok(paired)
              : Err(ApiError(code: .serviceUnavailable, message: 'Late.')),
        );
        await tester.pump();
        expect(cubit.state, isA<OnlineArenaLoading>());
        expect(opened, isEmpty);
        await answer(tester, const OnlineArenaDto());
        expect(shown().view, isNull);
        await tester.pump(OnlineArenaDto.askInterval * 2);
        expect(repository.calls, ['load', 'find', 'load']);
      },
    );

    open(
      'an answer after the end changes nothing, ${isGood ? 'good' : 'bad'}',
      (tester) async {
        await load(tester, waiting);
        await tester.pump(OnlineArenaDto.askInterval);
        await cubit.close();
        await (isGood ? answer(tester, paired) : fail(tester));
        await tester.pump(OnlineArenaDto.askInterval * 2);
        expect(opened, isEmpty);
        expect(repository.calls, ['load', 'find']);
      },
    );
  }

  open('a session that ran out leads to signing in', (tester) async {
    await load(tester, waiting);
    await tester.pump(OnlineArenaDto.askInterval);
    asked.last.complete(
      Err(ApiError(code: .unauthorized, message: 'Sign in.')),
    );
    await tester.pump();
    expect(cubit.state, isA<OnlineArenaSignedOut>());
    await tester.pump(OnlineArenaDto.askInterval * 2);
    expect(repository.calls, ['load', 'find']);
  });

  open('trying again signs in again first', (tester) async {
    await cubit.close();
    repository
      ..isSignedIn = false
      ..isServerGone = true;
    late final OnlineArenaCubit other;
    other = cubit = OnlineArenaCubit(
      engine: engine,
      repository: repository,
      reconnect: () async {
        repository.isSignedIn = true;
        // As the app does when somebody is signed in.
        unawaited(other.load());
      },
    );
    await cubit.load();
    expect(cubit.state, isA<OnlineArenaFailure>());
    unawaited(cubit.retry());
    await tester.pump();
    expect(repository.calls, ['load']);
    await answer(tester, ready);
    expect(shown().view, isNotNull);
  });

  open('cards that this page does not know are a failure', (tester) async {
    await load(
      tester,
      OnlineArenaDto(
        run: OnlineArenaRunDto(
          id: 'run',
          run: ArenaRun(seed: 0),
          leaderIds: const ['XX99-001'],
        ),
      ),
    );
    expect(cubit.state, isA<OnlineArenaFailure>());
  });
}

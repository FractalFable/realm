import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';

import '../sample_questions.dart';

void main() {
  late FakeTriviaQuestionRepository repository;
  late TriviaQuestionsCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = sampleRepository();
    cubit = TriviaQuestionsCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  List<String> ids() => [
    for (final question in (cubit.state as TriviaQuestionsReady).all.questions)
      question.id,
  ];

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const TriviaQuestionsLoading(),
        TriviaQuestionsFailure(offline),
        const TriviaQuestionsLoading(),
        TriviaQuestionsReady(TriviaQuestionsDto([legs, ocean])),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(refusals, 0);
  });

  test('only the last of two fetches counts', () async {
    final slow = Completer<void>();
    repository
      ..errors.add(offline)
      ..delay = slow.future;
    final first = cubit.load();
    repository.delay = null;
    await cubit.load();
    slow.complete();
    await first;
    expect(ids(), ['legs', 'ocean']);
  });

  test('has the change, also when the server refused it', () async {
    await cubit.load();
    await cubit.delete('legs');
    expect(ids(), ['ocean']);
    repository
      ..questions = []
      ..errors.add(offline);
    final result = await cubit.delete('ocean');
    expect(result.errorOrNull, offline);
    expect(ids(), isEmpty);
  });

  test('a failed change keeps the questions while offline', () async {
    await cubit.load();
    repository.errors.addAll([offline, offline]);
    await cubit.delete('legs');
    expect(ids(), ['legs', 'ocean']);
  });

  test('forgets the questions if they are unknown after a change', () async {
    await cubit.load();
    repository.errors.addAll([null, offline]);
    await cubit.delete('legs');
    expect(cubit.state, TriviaQuestionsFailure(offline));
  });

  test('says so when the server refuses the person, also late', () async {
    await cubit.load();
    repository.errors.add(forbidden);
    await cubit.delete('legs');
    expect(refusals, 1);
    final slow = Completer<void>();
    repository
      ..errors.add(forbidden)
      ..delay = slow.future;
    final late = cubit.delete('legs');
    await cubit.close();
    slow.complete();
    await late;
    expect(refusals, 2);
  });
}

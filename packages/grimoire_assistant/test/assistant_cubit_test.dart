import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_assistant/grimoire_assistant.dart';
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'samples.dart';

void main() {
  late FakeAiRepository ai;
  late TestNotes notes;
  late AssistantCubit cubit;

  Future<void> start(AiChoice? choice) async {
    ai = FakeAiRepository(choice: choice);
    notes = TestNotes([garden, doctor, trip]);
    cubit = AssistantCubit(ai, notes, now: () => DateTime(2026, 12, 28));
    addTearDown(cubit.close);
    await cubit.load();
  }

  AssistantReady ready() => cubit.state as AssistantReady;
  Outcome last() => ready().exchanges.last.outcome;
  Future<void> settle() => pumpEventQueue();
  Future<void> ask(String question) async {
    expect(cubit.ask(question), isTrue);
    await settle();
  }

  String sent(LlmRequest request) => [
    request.instructions,
    for (final message in request.messages)
      switch (message) {
        LlmQuestion(:final text) => text,
        LlmAnswer(:final text) => text,
        _ => '$message',
      },
  ].join('\n');

  test('answers from the notes that fit, and says which', () async {
    await start(local);
    ai.answers.addAll(const [
      Ok('tomatoes, vegetables'),
      Ok('In May [1]. They give you a rash [2].'),
    ]);
    await ask('When do I plant tomatoes?');
    final answer = last() as Answered;
    expect({for (final s in answer.sources) s.noteId}, {'garden', 'doctor'});
    expect(answer.cited, {0, 1});
    expect(answer.withoutNumbers, 'In May. They give you a rash.');

    final [words, question] = ai.requests;
    expect(sent(words), isNot(contains('rash')), reason: 'no note yet');
    expect(sent(question), contains('Plant the tomatoes in May.'));
    expect(sent(question), contains('Today is 2026-12-28'));
    expect(sent(question), isNot(contains('Trieste')));
  });

  test('a cloud model gets only parts of notes that are open to it', () async {
    await start(cloud);
    await ask('When do I plant tomatoes?');
    expect(last(), isA<NothingFound>());
    expect(ai.requests, isEmpty, reason: 'there is nothing it may read');

    notes.setCloudAi({'garden'}, isAllowed: true);
    ai.answers.addAll(const [Ok('tomatoes'), Ok('In May [1].')]);
    await ask('When do I plant tomatoes?');
    expect((last() as Answered).sources.single.noteId, 'garden');
    expect(ai.requests.map(sent).join(), isNot(contains('rash')));
    expect(ai.requests.map(sent).join(), isNot(contains('Doctor')));
  });

  test('a note that is closed during the first request is not sent', () async {
    await start(cloud);
    notes.setCloudAi({'garden', 'trip'}, isAllowed: true);
    final gate = Completer<void>();
    ai.delay = gate.future;
    expect(cubit.ask('When do I plant tomatoes?'), isTrue);
    await settle();
    notes.setCloudAi({'garden'}, isAllowed: false);
    gate.complete();
    await settle();
    expect(last(), isA<NothingFound>());
    expect(ai.requests, hasLength(1));
  });

  test('earlier questions go along, but not one that failed', () async {
    await start(local);
    ai.answers.addAll(const [Ok('tomatoes'), Ok('In May [1].')]);
    await ask('When do I plant tomatoes?');
    ai.answers.add(const Err(.limit));
    await ask('And the lost question?');
    expect((last() as Failed).problem, LlmProblem.limit);
    ai.answers.addAll(const [Ok('Trieste, train'), Ok('At noon [1].')]);
    await ask('When does the train leave?');
    expect(ready().exchanges, hasLength(2));
    expect(ai.requests.last.messages, hasLength(3));
    expect(sent(ai.requests.last), contains('In May.'));
    expect(sent(ai.requests.last), isNot(contains('lost question')));
  });

  test('an answer from a note that is closed now does not go along', () async {
    await start(cloud);
    notes.setCloudAi({'garden', 'trip'}, isAllowed: true);
    ai.answers.addAll(const [Ok('tomatoes'), Ok('In May [1].')]);
    await ask('When do I plant tomatoes?');
    ai.answers.addAll(const [Ok('train'), Ok('At noon, after May [1].')]);
    await ask('When does the train leave?');
    ai.requests.clear();

    // While the first request is on its way.
    final gate = Completer<void>();
    ai.delay = gate.future;
    ai.answers.addAll(const [Ok('Trieste'), Ok('To Trieste [1].')]);
    cubit.ask('Where does the train go?');
    await settle();
    expect(sent(ai.requests.single), contains('In May'));
    notes.setCloudAi({'garden'}, isAllowed: false);
    gate.complete();
    await settle();
    expect(sent(ai.requests.last), isNot(contains('May')));
    expect(ready().exchanges, hasLength(3));

    ai.requests.clear();
    await ask('And the train back?');
    expect(ai.requests.map(sent).join(), isNot(contains('May')));
  });

  test('a number that no note has names none', () {
    const answer = Answered('See [99999999999999999999999], [0], [2] [1].', [
      (noteId: 'a', title: 'A'),
    ]);
    expect(answer.cited, {0});
  });

  test('a failed question can be asked again', () async {
    await start(local);
    ai.answers.add(const Err(.unreachable));
    await ask('When do I plant tomatoes?');
    cubit.retry();
    await settle();
    expect(last(), isA<Answered>());
    expect(ready().exchanges, hasLength(1));
    cubit.retry();
    expect(ready().isWaiting, isFalse, reason: 'it did not fail');
  });

  test('a cancelled question comes back, and its answer does not', () async {
    await start(local);
    final gate = Completer<void>();
    ai.delay = gate.future;
    cubit.ask('Tomatoes?');
    await settle();
    expect(cubit.ask('Another?'), isFalse, reason: 'one at a time');
    var isCancelled = false;
    unawaited(ai.requests.single.cancelled!.then((_) => isCancelled = true));
    expect(cubit.cancel(), 'Tomatoes?');
    expect(cubit.cancel(), isNull);
    gate.complete();
    await settle();
    expect(isCancelled, isTrue);
    expect(ready().exchanges, isEmpty);
  });

  test('another model starts another conversation', () async {
    await start(local);
    await ask('Tomatoes?');
    await cubit.choose(cloud);
    expect(ready().choice, cloud);
    expect(ready().exchanges, isEmpty);
    expect(ready().isTemporary, isFalse);
    ai.keeps = false;
    await cubit.choose(local);
    expect(ready().isTemporary, isTrue);
    cubit.forget();
    expect(cubit.state, isA<AssistantNotSetUp>());
    expect(ai.choice, isNull);
  });

  test('ends what is on its way when the notes are locked', () async {
    await start(local);
    final gate = Completer<void>();
    ai.delay = gate.future;
    cubit.ask('Tomatoes?');
    await settle();
    await cubit.close();
    await expectLater(ai.requests.single.cancelled, completes);
    gate.complete();
    await settle();
  });
}

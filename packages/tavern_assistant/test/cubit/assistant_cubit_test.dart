import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../samples.dart';

void main() {
  late FakeAssistantRepository repository;
  late AssistantCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeAssistantRepository();
    cubit = AssistantCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });

  ChangeStatus status([int index = 0]) =>
      cubit.state.exchanges.first.changes[index].status;

  test('asks with all that was said before', () async {
    repository.answers.add(Ok(AssistantAnswerDto('Tea.')));
    await cubit.ask(' What is sold out? ');
    await cubit.ask('Anything else?');
    expect(repository.asked.last.messages, const [
      AssistantMessageDto('What is sold out?', isQuestion: true),
      AssistantMessageDto('Tea.', isQuestion: false),
      AssistantMessageDto('Anything else?', isQuestion: true),
    ]);
    expect(
      repository.asked.last.clock.utcOffset,
      DateTime.now().timeZoneOffset,
    );
    expect(cubit.state.exchanges.last.answer, 'OK.');
    expect(cubit.state.isWaiting, isFalse);
  });

  test('ignores what cannot be asked, or not now', () async {
    await cubit.ask(' ');
    await cubit.ask('a' * (maxAssistantQuestionLength + 1));
    expect(cubit.state, const AssistantState());
    final late = Completer<void>();
    repository.delay = late.future;
    final first = cubit.ask('One');
    expect(cubit.state.isWaiting, isTrue);
    await cubit.ask('Two');
    late.complete();
    await first;
    expect(repository.asked, hasLength(1));
  });

  test('a long conversation loses its beginning', () async {
    for (var i = 0; i < 15; i++) {
      await cubit.ask('Question $i');
    }
    final AskAssistantRequest(:messages) = repository.asked.last;
    expect(messages.length, lessThanOrEqualTo(maxAssistantMessages));
    expect(messages.first.isQuestion, isTrue);
    expect(messages.last.text, 'Question 14');
    expect(cubit.state.exchanges, hasLength(15));
  });

  test('can ask again, or something else, after an error', () async {
    repository.answers
      ..add(Err(offline))
      ..add(Err(offline));
    await cubit.ask('One');
    expect(cubit.state.error, offline);
    await cubit.retry();
    expect(repository.asked.last.messages.single.text, 'One');
    expect(cubit.state.error, offline);
    await cubit.ask('Two');
    expect(repository.asked.last.messages.single.text, 'Two');
    expect(
      cubit.state,
      const AssistantState(exchanges: [Exchange('Two', answer: 'OK.')]),
    );
    await cubit.retry(); // Nothing to do.
    expect(repository.asked, hasLength(3));
  });

  test('changes nothing before the person confirms, and then once', () async {
    repository.answers.add(suggesting);
    await cubit.ask('Tea is out, and 2 kegs came.');
    expect(repository.carriedOut, isEmpty);
    expect([status(), status(1)], [ChangeStatus.open, ChangeStatus.open]);

    final late = Completer<void>();
    repository.delay = late.future;
    final sending = cubit.confirm(0, 1);
    expect(status(1), ChangeStatus.sending);
    await cubit.confirm(0, 1); // A second tap.
    late.complete();
    await sending;
    await cubit.confirm(0, 1);
    expect(repository.carriedOut, [delivery]);
    expect(status(1), ChangeStatus.done);

    cubit.dismiss(0, 0);
    await cubit.confirm(0, 0);
    expect(status(), ChangeStatus.dismissed);
    expect(repository.carriedOut, hasLength(1));

    // The assistant gets to know it.
    await cubit.ask('Thanks');
    final answer = repository.asked.last.messages[1].text;
    expect(answer, startsWith('Shall I?\n'));
    expect(answer, contains('Tea as sold out. The person did not want it.'));
    expect(answer, contains('2 x Lager to the stock. Confirmed and done.'));
  });

  test('does not offer to add a delivery twice', () async {
    repository.answers.add(suggesting);
    await cubit.ask('Tea is out, and 2 kegs came.');
    repository.errors.addAll([offline, offline, gone]);
    await cubit.confirm(0, 1);
    expect(status(1), ChangeStatus.unclear);
    await cubit.confirm(0, 1);
    cubit.dismiss(0, 1);
    expect(status(1), ChangeStatus.unclear);
    expect(repository.carriedOut, hasLength(1));

    // This can safely be sent again.
    await cubit.confirm(0, 0);
    expect(status(), ChangeStatus.failed);
    await cubit.confirm(0, 0);
    expect(cubit.state.exchanges.single.changes.first.error, gone);
    await cubit.confirm(0, 0);
    expect(status(), ChangeStatus.done);
  });

  test('a delivery that the server refused can be sent again', () async {
    repository.answers.add(suggesting);
    await cubit.ask('2 kegs came.');
    repository.errors.add(gone);
    await cubit.confirm(0, 1);
    expect(status(1), ChangeStatus.failed);
  });

  test('an answer keeps what was decided meanwhile', () async {
    repository.answers.add(suggesting);
    await cubit.ask('Tea is out.');
    final late = Completer<void>();
    repository.delay = late.future;
    final asking = cubit.ask('And beer?');
    cubit.dismiss(0, 0);
    late.complete();
    await asking;
    expect(status(), ChangeStatus.dismissed);
    expect(cubit.state.exchanges.last.answer, 'OK.');
  });

  test('nothing old gets into a new conversation', () async {
    repository.answers.add(suggesting);
    await cubit.ask('Tea is out.');
    final late = Completer<void>();
    repository.delay = late.future;
    final asking = cubit.ask('And beer?');
    cubit.startAgain();
    late.complete();
    await asking;
    expect(cubit.state, const AssistantState());
  });

  test('a delivery is never offered again while it is unclear', () async {
    for (final error in [
      offline,
      ApiError(code: .internalError, message: 'No.'),
      ApiError(code: .serviceUnavailable, message: 'No.'),
    ]) {
      cubit = AssistantCubit(repository, onRefused: () {});
      addTearDown(cubit.close);
      repository.answers.addAll([suggesting, suggesting, suggesting]);
      await cubit.ask('2 kegs came.');
      final late = Completer<void>();
      repository.delay = late.future;
      repository.errors.add(error);
      final sending = cubit.confirm(0, 1);
      cubit.startAgain(); // Not now.
      expect(status(1), ChangeStatus.sending);
      final asking = cubit.ask('Did it work?');
      expect(
        repository.asked.last.messages[1].text,
        contains('on its way. Do not suggest it again.'),
      );
      late.complete();
      await (sending, asking).wait;
      expect(status(1), ChangeStatus.unclear);
      final again = cubit.state.exchanges.last;
      expect(again.changes.last.status, ChangeStatus.held);
      expect(again.changes.first.status, ChangeStatus.open);

      cubit.startAgain();
      await cubit.ask('2 kegs came.');
      expect(status(1), ChangeStatus.held);
      await cubit.confirm(0, 1);
    }
    expect(repository.carriedOut, hasLength(3));
  });

  test('two cards for the same delivery do not both go out', () async {
    repository.answers.addAll([suggesting, suggesting]);
    await cubit.ask('2 kegs came.');
    await cubit.ask('2 kegs came.');
    final late = Completer<void>();
    repository.delay = late.future;
    final sending = cubit.confirm(0, 1);
    await cubit.confirm(1, 1);
    late.complete();
    await sending;
    expect(repository.carriedOut, hasLength(1));
    expect(cubit.state.exchanges.last.changes.last.status, ChangeStatus.held);
  });

  test('answers that come after it is closed do no harm', () async {
    repository.answers.add(suggesting);
    await cubit.ask('Tea is out.');
    final late = Completer<void>();
    repository.delay = late.future;
    final both = (cubit.confirm(0, 1), cubit.ask('And beer?')).wait;
    await cubit.close();
    late.complete();
    await both;
    expect(repository.carriedOut, [delivery]);
  });

  test('says when the server refuses the person', () async {
    repository.answers.add(Err(refused));
    await cubit.ask('Hi');
    expect(refusals, 1);
    repository.answers.add(suggesting);
    await cubit.retry();
    repository.errors.add(refused);
    await cubit.confirm(0, 0);
    expect(refusals, 2);
  });

  test('what it sends back is never too long', () async {
    repository.answers.add(
      Ok(
        AssistantAnswerDto(
          '🍺' * (maxAssistantAnswerLength ~/ 2),
          proposals: const [delivery],
        ),
      ),
    );
    await cubit.ask('Hi');
    await cubit.ask('Go on');
    final answer = repository.asked.last.messages[1].text;
    expect(answer.length, lessThanOrEqualTo(maxAssistantAnswerLength));
    expect(answer, endsWith('Not confirmed yet.)'));
  });
}
